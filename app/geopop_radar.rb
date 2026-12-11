# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "geo_probe"

# **************************************
module Mtaani
# **************************************
  # Probes the demographic scalar field around a target {Mtaani::GeoTag} using a
  # three-tier Z / X / J spatial reference frame:
  # - Z sphere (60 km): regional background population and areal density
  # - X center lens (5, 10, 20, 60 km): immediate local spot-meters
  # - Six hexagonal J lenses (5, 10, 20 km at 30 km spacing): directional horizon
  #
  # Computes areal densities, Z-capture ratios, per-lens 20 km {Mtaani::GravityArrow}
  # vectors, 5 km S.* structure pinhole counts when @5 population is zero, and
  # retained discrete Laplacian / asymmetry diagnostics without heuristic labels.
  #
  # Usage:
  #   target = Mtaani::GeoTag.new_from_raw(34.2243, -118.0570)
  #   radar  = Mtaani::GeopopRadar.new(target)
  #   radar.hex_lenses.map(&:arrow)
# **************************************
  class GeopopRadar
# **************************************
    RADII_KM                 = Environ::Constants::POP_MATRIX_RADII_KM
    LENS_RADII_KM            = Environ::Constants::LENS_RADII_KM
    LOCAL_ARROW_RADIUS_KM    = Environ::Constants::LOCAL_ARROW_RADIUS_KM
    SPOT_PROXY_RADIUS_KM     = Environ::Constants::SPOT_PROXY_RADIUS_KM
    HEX_SPACING_KM           = Environ::Constants::HEX_SPACING_KM
    STENCIL_SAMPLE_RADIUS_KM = Environ::Constants::STENCIL_SAMPLE_RADIUS_KM
    MAX_ENVELOPE_KM          = Environ::Constants::MAX_ENVELOPE_KM
    HEX_VERTEX_COUNT         = Environ::Constants::HEX_VERTEX_COUNT
    HEX_AZIMUTHS_DEG         = Environ::Constants::HEX_AZIMUTHS_DEG
    KM_PER_DEG_LAT           = Environ::Constants::KM_PER_DEGREE_LAT
    DEG_TO_RAD               = Environ::Constants::DEG_TO_RAD
    RAD_TO_DEG               = Environ::Constants::RAD_TO_DEG
    MIN_POLAR_COS_LAT        = Environ::Constants::MIN_POLAR_COS_LAT
    FULL_CIRCLE_DEG          = Environ::Constants::FULL_CIRCLE_DEG
    PULL_SOFTENING_KM        = Environ::Constants::PULL_SOFTENING_KM
    PULL_DIST_EXPONENT       = Environ::Constants::PULL_DIST_EXPONENT
    PULL_REF_MAX             = Environ::Constants::PULL_REF_MAX
    PULL_WEIGHT_EXPONENT     = Environ::Constants::PULL_WEIGHT_EXPONENT
    WEIGHT_SCALE_MIN         = Environ::Constants::WEIGHT_SCALE_MIN
    WEIGHT_SCALE_MAX         = Environ::Constants::WEIGHT_SCALE_MAX

    attr_reader :target_geotag, :envelope_pop, :envelope_density, :center_lens, :hex_lenses

# **************************************
    # Validates +target_geotag+ and +probe+, delegates empirical field
    # assembly to private {#action!}, and freezes the immutable value object.
    #
    # @param target_geotag [Mtaani::GeoTag] target coordinate value object
    # @param probe [#pop_spatial, #spot_counts_within] spatial probe service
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
    # Serializes Z-sphere envelope metrics and all 7 {Mtaani::RadarLens}
    # objects into a Hash.
    #
    # @return [Hash]
# **************************************
    def to_h
      {
        target_geotag:    @target_geotag.to_h,
        envelope_pop:     @envelope_pop,
        envelope_density: @envelope_density,
        center_lens:      serialize_lens(@center_lens),
        hex_lenses:       @hex_lenses.map { |lens| serialize_lens(lens) }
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
    # Verifies that +probe+ implements +:pop_spatial+ and +:spot_counts_within+.
# **************************************
    def validate_probe!(probe)
      unless probe.respond_to?(:pop_spatial) && probe.respond_to?(:spot_counts_within)
        raise Mtaani::MinorError, "probe must respond to :pop_spatial and :spot_counts_within (got #{probe.class})"
      end
    end

# **************************************
    # Executes the single Z-envelope spatial query, builds raw lens profiles,
    # batches 5 km S.* pinhole queries for @5 == 0 lenses, and freezes lenses.
# **************************************
    def action!(probe)
      geo_pops          = probe.pop_spatial(@target_geotag, radius_km: MAX_ENVELOPE_KM)
      @envelope_pop     = accumulate_pops(@target_geotag, geo_pops, [MAX_ENVELOPE_KM]).first
      @envelope_density = areal_density(@envelope_pop, MAX_ENVELOPE_KM)

      lens_specs  = build_lens_specs
      raw_entries = lens_specs.map { |spec| evaluate_lens_raw(spec, geo_pops, probe) }
      spot_counts = fetch_zero_pop_spot_counts(probe, raw_entries)

      lenses       = raw_entries.map { |entry| finalize_lens(entry, spot_counts) }
      @center_lens = lenses.first
      @hex_lenses  = lenses.drop(1).freeze
    end

# **************************************
    # Defines geometry metadata for X (:center) and the 6 J (:hex_0..:hex_5)
    # lenses positioned at +HEX_SPACING_KM+ along +HEX_AZIMUTHS_DEG+.
# **************************************
    def build_lens_specs
      center_spec = {
        id:          :center,
        azimuth_deg: nil,
        lens_geotag: @target_geotag,
        radii_km:    RADII_KM
      }

      cos_lat   = [Math.cos(@target_geotag.lat * DEG_TO_RAD).abs, MIN_POLAR_COS_LAT].max
      hex_specs = HEX_AZIMUTHS_DEG.each_with_index.map do |azimuth_deg, idx|
        az_rad = azimuth_deg * DEG_TO_RAD
        v_lat  = @target_geotag.lat + ((HEX_SPACING_KM * Math.cos(az_rad)) / KM_PER_DEG_LAT)
        v_lon  = @target_geotag.lon + ((HEX_SPACING_KM * Math.sin(az_rad)) / (KM_PER_DEG_LAT * cos_lat))

        {
          id:          :"hex_#{idx}",
          azimuth_deg: azimuth_deg,
          lens_geotag: GeoTag.new(lat: v_lat, lon: v_lon),
          radii_km:    LENS_RADII_KM
        }
      end

      [center_spec, *hex_specs]
    end

# **************************************
    # Computes cumulative populations, areal densities, Z-capture ratios, and
    # the 20 km {Mtaani::GravityArrow} relative to +spec[:lens_geotag]+.
# **************************************
    def evaluate_lens_raw(spec, geo_pops, probe)
      lens_tag    = spec[:lens_geotag]
      radii       = spec[:radii_km]
      pops        = accumulate_pops(lens_tag, geo_pops, radii)
      densities   = pops.zip(radii).map { |pop, r_km| areal_density(pop, r_km) }
      z_ratios    = pops.map { |pop| @envelope_pop.zero? ? 0.0 : (pop.to_f / @envelope_pop) }
      arrow       = build_gravity_arrow(lens_tag, geo_pops)
      arrow       = resolve_fallback_arrow(lens_tag, probe) if spec[:id] == :center && arrow.nil?
      local_arrow = spec[:id] == :center ? build_local_gravity_arrow(lens_tag, geo_pops, probe) : nil

      spec.merge(
        pops:             pops.freeze,
        densities:        densities.freeze,
        z_capture_ratios: z_ratios.freeze,
        arrow:            arrow,
        local_arrow:      local_arrow
      )
    end

# **************************************
    # Queries +probe.spot_counts_within+ in one batch for every lens whose
    # inner @5 population is zero.
# **************************************
    def fetch_zero_pop_spot_counts(probe, raw_entries)
      zero_tags = raw_entries.select { |e| e[:pops].first.zero? }.map { |e| e[:lens_geotag] }
      return {} if zero_tags.empty?

      probe.spot_counts_within(zero_tags, radius_km: SPOT_PROXY_RADIUS_KM)
    end

# **************************************
    # Builds an immutable {Mtaani::RadarLens} attaching +spot_count_5km+ when
    # @5 population is zero (+nil+ otherwise).
# **************************************
    def finalize_lens(entry, spot_counts)
      spot_count = entry[:pops].first.zero? ? spot_counts.fetch(entry[:lens_geotag], 0) : nil

      RadarLens.new(
        id:               entry[:id],
        azimuth_deg:      entry[:azimuth_deg],
        lens_geotag:      entry[:lens_geotag],
        radii_km:         entry[:radii_km],
        pops:             entry[:pops],
        densities:        entry[:densities],
        z_capture_ratios: entry[:z_capture_ratios],
        spot_count_5km:   spot_count,
        arrow:            entry[:arrow],
        local_arrow:      entry[:local_arrow]
      )
    end

# **************************************
    # Sums populations within each concentric radius around +origin_tag+.
# **************************************
    def accumulate_pops(origin_tag, geo_pops, radii_km)
      radii_km.map do |radius_km|
        geo_pops.sum do |gp|
          origin_tag.distance_to(gp.geotag) <= radius_km ? gp.population : 0
        end
      end
    end

# **************************************
    # Computes areal population density (persons / km^2) for a circular disk.
# **************************************
    def areal_density(pop, radius_km)
      pop.to_f / (Math::PI * (radius_km**2))
    end

# **************************************
    # Identifies the highest-pull {Mtaani::GeoPop} within +STENCIL_SAMPLE_RADIUS_KM+
    # of +lens_tag+ and constructs its {Mtaani::GravityArrow}. Returns +nil+
    # when no populated place falls inside the 20 km disk.
# **************************************
def build_gravity_arrow(lens_tag, geo_pops)
      best = nil

      geo_pops.each do |gp|
        dist_km = lens_tag.distance_to(gp.geotag)
        next if dist_km > STENCIL_SAMPLE_RADIUS_KM

        pull = gp.population.to_f / ((1.0 + (dist_km / PULL_SOFTENING_KM))**PULL_DIST_EXPONENT)
        if best.nil? || pull > best[:pull] || (pull == best[:pull] && gp.population > best[:gp].population)
          best = { gp: gp, dist_km: dist_km, pull: pull }
        end
      end

      return nil if best.nil?

      construct_gravity_arrow(lens_tag, best[:gp], best[:dist_km], best[:pull])
    end

# **************************************
    # Resolves a fallback {Mtaani::GravityArrow} from the nearest settlement
    # (including +population = 0+) when +:center+ finds no populated anchor.
# **************************************
    def resolve_fallback_arrow(lens_tag, probe)
      return nil unless probe.respond_to?(:nearest_settlement)

      anchor = probe.nearest_settlement(lens_tag)
      return nil if anchor.nil?

      dist_km = lens_tag.distance_to(anchor.geotag)
      construct_gravity_arrow(lens_tag, anchor, dist_km, 0.0)
    end

# **************************************
# Constructs the 5 km local {Mtaani::GravityArrow} for +:center+: selects
# the largest populated (+population > 0+) +P.PPL*+ / +A.ADM3+ record within
# +LOCAL_ARROW_RADIUS_KM+ strictly by population (breaking ties by shorter
# distance, then name), or falls back to the nearest unpopulated record
# within +LOCAL_ARROW_RADIUS_KM+ when none is populated.
# **************************************
    def build_local_gravity_arrow(lens_tag, geo_pops, probe)
      best = nil

      geo_pops.each do |gp|
        dist_km = lens_tag.distance_to(gp.geotag)
        next if dist_km > LOCAL_ARROW_RADIUS_KM

        sort_key = [-gp.population, dist_km, gp.name]
        if best.nil? || (sort_key <=> best[:sort_key]).negative?
          best = { gp: gp, dist_km: dist_km, sort_key: sort_key }
        end
      end

      if best
        anchor  = best[:gp]
        dist_km = best[:dist_km]
        pull    = anchor.population.to_f / ((1.0 + (dist_km / PULL_SOFTENING_KM))**PULL_DIST_EXPONENT)
        return construct_gravity_arrow(lens_tag, anchor, dist_km, pull)
      end

      return nil unless probe.respond_to?(:nearest_settlement)

      fallback = probe.nearest_settlement(lens_tag, radius_km: LOCAL_ARROW_RADIUS_KM)
      return nil if fallback.nil?

      dist_km = lens_tag.distance_to(fallback.geotag)
      construct_gravity_arrow(lens_tag, fallback, dist_km, 0.0)
    end

# **************************************
    # Instantiates an immutable {Mtaani::GravityArrow} from +lens_tag+ to +anchor+.
# **************************************
    def construct_gravity_arrow(lens_tag, anchor, dist_km, pull)
      GravityArrow.new(
        name:          anchor.name,
        anchor_geotag: anchor.geotag,
        geotag_delta:  {
          d_lat: anchor.geotag.lat - lens_tag.lat,
          d_lon: anchor.geotag.lon - lens_tag.lon
        }.freeze,
        distance_km:   dist_km,
        bearing_deg:   compass_bearing(lens_tag, anchor.geotag, dist_km),
        population:    anchor.population,
        weight:        scale_pull_weight(pull)
      )
    end

# **************************************
    # Maps gravitational pull onto integer thickness scale (1..100) via power-law curve.
# **************************************
    def scale_pull_weight(pull)
      ratio = (pull / PULL_REF_MAX)**PULL_WEIGHT_EXPONENT
      (ratio * WEIGHT_SCALE_MAX).round.clamp(WEIGHT_SCALE_MIN, WEIGHT_SCALE_MAX)
    end

# **************************************
    # Computes forward compass azimuth (0.0 = North, 90.0 = East) from +origin_tag+
    # to +dest_tag+. Returns 0.0 when +dist_km+ is zero.
# **************************************
    def compass_bearing(origin_tag, dest_tag, dist_km)
      return 0.0 if dist_km.zero?

      lat1  = origin_tag.lat * DEG_TO_RAD
      lat2  = dest_tag.lat * DEG_TO_RAD
      d_lon = (dest_tag.lon - origin_tag.lon) * DEG_TO_RAD

      y = Math.sin(d_lon) * Math.cos(lat2)
      x = (Math.cos(lat1) * Math.sin(lat2)) - (Math.sin(lat1) * Math.cos(lat2) * Math.cos(d_lon))
      ((Math.atan2(y, x) * RAD_TO_DEG) % FULL_CIRCLE_DEG)
    end

# **************************************
    # Converts a {Mtaani::RadarLens} into a plain Hash for {#to_h}.
# **************************************
    def serialize_lens(lens)
      {
        id:               lens.id,
        azimuth_deg:      lens.azimuth_deg,
        lens_geotag:      lens.lens_geotag.to_h,
        radii_km:         lens.radii_km,
        pops:             lens.pops,
        densities:        lens.densities,
        z_capture_ratios: lens.z_capture_ratios,
        spot_count_5km:   lens.spot_count_5km,
        arrow:            serialize_arrow(lens.arrow),
        local_arrow:      serialize_arrow(lens.local_arrow)
      }
    end

# **************************************
    # Serializes a {Mtaani::GravityArrow} into a plain Hash (+nil+ when absent).
# **************************************
    def serialize_arrow(arrow)
      return nil if arrow.nil?

      {
        name:          arrow.name,
        anchor_geotag: arrow.anchor_geotag.to_h,
        geotag_delta:  arrow.geotag_delta,
        distance_km:   arrow.distance_km,
        bearing_deg:   arrow.bearing_deg,
        population:    arrow.population,
        weight:        arrow.weight
      }
    end

# **************************************
  end   # class
end  # module
