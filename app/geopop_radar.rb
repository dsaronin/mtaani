# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/geo_tag"
require_relative "../lib/mtaani/geo_pop"
require_relative "../lib/mtaani/error"
require_relative "geo_probe"

# **************************************
module Mtaani
# **************************************
  # Probes the demographic scalar field around a target {Mtaani::GeoTag} using a
  # regular 6-vertex hexagonal spatial stencil and discrete 2D Laplacian /
  # gradient operators to classify +population_density+ (:urban, :suburban,
  # :urban_fringe, :rural, :desolate) and measure directional urban pull.
  #
  # Usage:
  #   target = Mtaani::GeoTag.new_from_raw(34.2243, -118.0570)
  #   radar  = Mtaani::GeopopRadar.new(target)
  #   radar.population_density # => :urban_fringe
# **************************************
  class GeopopRadar
# **************************************
    RADII_KM                 = Environ::Constants::POP_MATRIX_RADII_KM
    HEX_SPACING_KM           = Environ::Constants::HEX_SPACING_KM
    STENCIL_SAMPLE_RADIUS_KM = Environ::Constants::STENCIL_SAMPLE_RADIUS_KM
    MAX_ENVELOPE_KM          = Environ::Constants::MAX_ENVELOPE_KM
    HEX_VERTEX_COUNT         = Environ::Constants::HEX_VERTEX_COUNT
    HEX_ANGLES_RAD           = Environ::Constants::HEX_ANGLES_RAD
    KM_PER_DEG_LAT           = Environ::Constants::KM_PER_DEGREE_LAT
    DEG_TO_RAD               = Environ::Constants::DEG_TO_RAD
    RAD_TO_DEG               = Environ::Constants::RAD_TO_DEG
    MIN_POLAR_COS_LAT        = Environ::Constants::MIN_POLAR_COS_LAT
    FULL_CIRCLE_DEG          = Environ::Constants::FULL_CIRCLE_DEG
    POPULATION_DENSITIES     = Environ::Constants::POPULATION_DENSITIES
    LANDMARK_DENSITIES       = Environ::Constants::LANDMARK_DENSITIES
    LOG_URBAN_THRESHOLD      = Environ::Constants::LOG_URBAN_THRESHOLD
    LOG_SUBURBAN_THRESHOLD   = Environ::Constants::LOG_SUBURBAN_THRESHOLD
    LOG_RURAL_THRESHOLD      = Environ::Constants::LOG_RURAL_THRESHOLD
    URBAN_LAPLACIAN_MAX      = Environ::Constants::URBAN_LAPLACIAN_MAX
    FRINGE_LAPLACIAN_MIN     = Environ::Constants::FRINGE_LAPLACIAN_MIN
    FRINGE_ASYMMETRY_MIN     = Environ::Constants::FRINGE_ASYMMETRY_MIN
    LOG_MASS_OFFSET          = Environ::Constants::LOG_MASS_OFFSET
    LAPLACIAN_NUMERATOR      = Environ::Constants::LAPLACIAN_NUMERATOR
    LAPLACIAN_DENOMINATOR    = Environ::Constants::LAPLACIAN_DENOMINATOR
    GRADIENT_DENOMINATOR     = Environ::Constants::GRADIENT_DENOMINATOR
    MIN_NORM_DENOMINATOR     = Environ::Constants::MIN_NORM_DENOMINATOR

    attr_reader :target_geotag, :pop_matrix, :center_log_mass, :vertex_log_masses, :gradient_vector

# **************************************
    # Validates +target_geotag+ and +probe+, delegates spatial field computation
    # to private {#action!}, and freezes the resulting immutable value object.
    #
    # @param target_geotag [Mtaani::GeoTag] target coordinate value object
    # @param probe [#pop_spatial] spatial probe service (default: {Mtaani::GeoProbe.new})
    # @raise [Mtaani::MinorError] if +target_geotag+ or +probe+ is invalid
# **************************************
    def initialize(target_geotag, probe: Mtaani::GeoProbe.new)
      validate_target!(target_geotag)
      validate_probe!(probe)

      @target_geotag = target_geotag
      action!(probe)
      freeze
    end

# **************************************
    # Computes the 7-point hexagonal discrete 2D Laplacian:
    #   (2 / (3 * h^2)) * (sum(V_k) - 6 * C)
    #
    # @return [Float]
# **************************************
    def raw_laplacian
      scale = LAPLACIAN_NUMERATOR / (LAPLACIAN_DENOMINATOR * (HEX_SPACING_KM**2))
      scale * (@vertex_log_masses.sum - (HEX_VERTEX_COUNT * @center_log_mass))
    end

# **************************************
    # Computes scale-invariant local curvature bounded within (-1.0..1.0).
    #
    # @return [Float]
# **************************************
    def normalized_laplacian
      mean_vertex = @vertex_log_masses.sum / HEX_VERTEX_COUNT.to_f
      denominator = [@center_log_mass, mean_vertex, MIN_NORM_DENOMINATOR].max
      (mean_vertex - @center_log_mass) / denominator
    end

# **************************************
    # Measures the steepness of the climb toward urbanization (log-pop/km).
    #
    # @return [Float]
# **************************************
    def gradient_magnitude
      grad_x, grad_y = @gradient_vector
      Math.hypot(grad_x, grad_y)
    end

# **************************************
    # Returns the compass bearing (0.0 = North, 90.0 = East) pointing in the
    # direction of steepest population increase. Returns 0.0 when gradient
    # magnitude is zero.
    #
    # @return [Float] bearing in degrees within (0.0...360.0)
# **************************************
    def gradient_bearing_deg
      return 0.0 if gradient_magnitude.zero?

      grad_x, grad_y = @gradient_vector
      ((Math.atan2(grad_x, grad_y) * RAD_TO_DEG) % FULL_CIRCLE_DEG)
    end

# **************************************
    # Measures directional anisotropy across the 6 hexagonal vertices (0.0..1.0).
    #
    # @return [Float]
# **************************************
    def vertex_asymmetry
      v_max = @vertex_log_masses.max
      v_min = @vertex_log_masses.min
      (v_max - v_min) / [v_max, MIN_NORM_DENOMINATOR].max
    end

# **************************************
    # Classifies the demographic regime into one of +POPULATION_DENSITIES+.
    #
    # @return [Symbol] :urban, :suburban, :urban_fringe, :rural, or :desolate
# **************************************
    def population_density
      norm_lap = normalized_laplacian

      return :urban        if @center_log_mass >= LOG_URBAN_THRESHOLD && norm_lap <= URBAN_LAPLACIAN_MAX
      return :suburban     if @center_log_mass >= LOG_SUBURBAN_THRESHOLD && norm_lap.abs < FRINGE_LAPLACIAN_MIN
      return :urban_fringe if @center_log_mass < LOG_SUBURBAN_THRESHOLD &&
                              norm_lap >= FRINGE_LAPLACIAN_MIN &&
                              vertex_asymmetry >= FRINGE_ASYMMETRY_MIN

      envelope_log_mass = Math.log10(@pop_matrix.last + LOG_MASS_OFFSET)
      envelope_log_mass >= LOG_RURAL_THRESHOLD ? :rural : :desolate
    end

# **************************************
    # True when +population_density+ indicates an urban-fringe boundary or
    # desolate terrain where physiographic landmarks should outrank settlements.
    #
    # @return [Boolean]
# **************************************
    def prefer_landmark?
      LANDMARK_DENSITIES.include?(population_density)
    end

# **************************************
    # Serializes core field attributes and derived diagnostic metrics into a Hash.
    #
    # @return [Hash]
# **************************************
    def to_h
      {
        target_geotag:        @target_geotag.to_h,
        pop_matrix:           @pop_matrix,
        center_log_mass:      @center_log_mass,
        vertex_log_masses:    @vertex_log_masses,
        raw_laplacian:        raw_laplacian,
        normalized_laplacian: normalized_laplacian,
        gradient_vector:      @gradient_vector,
        gradient_magnitude:   gradient_magnitude,
        gradient_bearing_deg: gradient_bearing_deg,
        vertex_asymmetry:     vertex_asymmetry,
        population_density:   population_density,
        prefer_landmark:      prefer_landmark?
      }
    end

    private

# **************************************
    # Verifies that +target_geotag+ is a {Mtaani::GeoTag} with valid bounds.
# **************************************
    def validate_target!(target_geotag)
      unless target_geotag.is_a?(Mtaani::GeoTag)
        raise Mtaani::MinorError, "target_geotag must be a Mtaani::GeoTag (got #{target_geotag.class})"
      end

      GeoTag.new_from_raw(target_geotag.lat, target_geotag.lon)
    end

# **************************************
    # Verifies that +probe+ implements the +pop_spatial+ service contract.
# **************************************
    def validate_probe!(probe)
      return if probe.respond_to?(:pop_spatial)

      raise Mtaani::MinorError, "probe must respond to :pop_spatial (got #{probe.class})"
    end

# **************************************
    # Queries +probe.pop_spatial+ once and populates the core scalar field
    # attributes around +@target_geotag+.
# **************************************
    def action!(probe)
      geo_pops           = probe.pop_spatial(@target_geotag, radius_km: MAX_ENVELOPE_KM)
      @pop_matrix        = compute_pop_matrix(geo_pops).freeze
      @center_log_mass   = integrate_log_mass(@target_geotag, geo_pops, STENCIL_SAMPLE_RADIUS_KM)
      vertices           = project_hex_vertices
      @vertex_log_masses = vertices.map { |v_tag| integrate_log_mass(v_tag, geo_pops, STENCIL_SAMPLE_RADIUS_KM) }.freeze
      @gradient_vector   = compute_gradient_vector(@vertex_log_masses).freeze
    end

# **************************************
    # Accumulates raw population totals across +RADII_KM+ around +@target_geotag+.
# **************************************
    def compute_pop_matrix(geo_pops)
      RADII_KM.map do |radius_km|
        geo_pops.sum do |geo_pop|
          @target_geotag.distance_to(geo_pop.geotag) <= radius_km ? geo_pop.population : 0
        end
      end
    end

# **************************************
    # Projects the 6 regular hexagonal stencil vertices at +HEX_SPACING_KM+
    # around +@target_geotag+ using tangent-plane cosine-latitude scaling.
# **************************************
    def project_hex_vertices
      cos_lat = [Math.cos(@target_geotag.lat * DEG_TO_RAD).abs, MIN_POLAR_COS_LAT].max

      HEX_ANGLES_RAD.map do |theta|
        v_lat = @target_geotag.lat + ((HEX_SPACING_KM * Math.sin(theta)) / KM_PER_DEG_LAT)
        v_lon = @target_geotag.lon + ((HEX_SPACING_KM * Math.cos(theta)) / (KM_PER_DEG_LAT * cos_lat))
        GeoTag.new(lat: v_lat, lon: v_lon)
      end
    end

# **************************************
    # Integrates population within +sample_radius_km+ of +origin_tag+ and
    # transforms the sum via +Math.log10(pop + 1.0)+.
# **************************************
    def integrate_log_mass(origin_tag, geo_pops, sample_radius_km)
      total_pop = geo_pops.sum do |geo_pop|
        origin_tag.distance_to(geo_pop.geotag) <= sample_radius_km ? geo_pop.population : 0
      end

      Math.log10(total_pop + LOG_MASS_OFFSET)
    end

# **************************************
    # Computes the discrete 2D first-derivative vector +[grad_x, grad_y]+
    # across the 6 hexagonal vertex log-masses (log-pop/km).
# **************************************
    def compute_gradient_vector(vertex_log_masses)
      denom  = GRADIENT_DENOMINATOR * HEX_SPACING_KM
      grad_x = HEX_ANGLES_RAD.each_with_index.sum { |theta, i| vertex_log_masses[i] * Math.cos(theta) } / denom
      grad_y = HEX_ANGLES_RAD.each_with_index.sum { |theta, i| vertex_log_masses[i] * Math.sin(theta) } / denom
      [grad_x, grad_y]
    end

# **************************************
  end   # class
end  # module
