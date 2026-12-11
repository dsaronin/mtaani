# frozen_string_literal: true
# **************************************

require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../lib/mtaani/geo_tag"
require_relative "../lib/mtaani/geo_pop"
require_relative "../lib/mtaani/error"
require_relative "models/place"

# **************************************
module Mtaani
# **************************************
  # Read-only spatial proximity probe for empirical inspection of the MTAANI
  # SQLite3 GeoNames database. Queries {Mtaani::Place} within a Haversine radius
  # around a target {Mtaani::GeoTag} and resolves administrative context without
  # synthetic fallbacks.
  #
  # Class Parameters:
  # - +db_path+ [String] (optional) path to SQLite database file
  #   (default: +Environ.instance.db_path+).
  #
  # Usage:
  #   probe   = Mtaani::GeoProbe.new
  #   target  = Mtaani::GeoTag.new_from_raw(-6.7689, 39.2547)
  #   results = probe.probe(target, radius_km: 5.0)
# **************************************
  class GeoProbe
# **************************************
    include Environ::Coercion

    DEFAULT_RADIUS_KM       = Environ::Constants::DEFAULT_FEATURE_RADIUS_KM
    DEFAULT_LOCAL_RADIUS_KM = Environ::Constants::DEFAULT_LOCAL_RADIUS_KM
    MAX_ENVELOPE_KM         = Environ::Constants::MAX_ENVELOPE_KM
    SPOT_PROXY_RADIUS_KM    = Environ::Constants::SPOT_PROXY_RADIUS_KM
    RADIUS_RANGE            = Environ::Constants::RADIUS_KM_RANGE
    POP_MATRIX_RADII_KM     = Environ::Constants::POP_MATRIX_RADII_KM
    ADMIN_CLASS             = Environ::Constants::ADMIN_CLASS
    ADMIN_SUBDIVISION_CODES = Environ::Constants::ADMIN_SUBDIVISION_CODES

    attr_reader :db_path

# **************************************
    # Initializes a spatial probe bound to +db_path+.
    # Performs no disk or database I/O.
    #
    # @param db_path [String] path to target SQLite database file
    # @raise [Mtaani::MajorError] if +db_path+ is blank
# **************************************
    def initialize(db_path: Environ.instance.db_path)
      path = db_path.to_s.strip
      raise Mtaani::MajorError, "db_path must not be blank" if path.empty?

      @db_path = path
    end

# **************************************
    # Returns all non-stream places within +radius_km+ of +target_geotag+,
    # sorted ascending by great-circle distance.
    #
    # @param target_geotag [Mtaani::GeoTag] target coordinate value object
    # @param radius_km [Numeric, String] search radius in km (default: 5.0)
    # @return [Array<Hash>] matched rows with raw administrative values
    # @raise [Mtaani::MinorError] if +target_geotag+ or +radius_km+ is invalid
    # @raise [Mtaani::MajorError] if the DB file is missing or invalid
# **************************************
    def probe(target_geotag, radius_km: DEFAULT_RADIUS_KM)
      target = validate_geotag(target_geotag)
      radius = coerce_radius(radius_km)

      Database.with_connection(db_path: @db_path, verify_schema: true) do
        rows = Mtaani::Place.non_stream_candidates_in_box(target.bounding_box(radius))
        filter_and_sort(rows, target, radius)
      end
    end

# **************************************
# Returns non-settlement, non-administrative feature records (excluding
# feature_class P and A) within +radius_km+ of +target_geotag+, sorted
# ascending by great-circle distance.
#
# @param target_geotag [Mtaani::GeoTag] target coordinate value object
# @param radius_km [Numeric, String] search radius in km (default: 5.0)
# @return [Array<Hash>] matched feature rows sorted nearest-to-farthest
# **************************************
    def probe_features(target_geotag, radius_km: DEFAULT_RADIUS_KM)
      target = validate_geotag(target_geotag)
      radius = coerce_radius(radius_km)

      Database.with_connection(db_path: @db_path, verify_schema: true) do
        rows     = Mtaani::Place.dataset_candidates_in_box(target.bounding_box(radius))
        features = rows.reject { |pl| %w[P A].include?(pl.feature_class) }
        matches  = []

        each_within_radius(features, target, radius) do |place, _candidate_tag, dist_km|
          matches << {
            name:           place.name,
            code:           place.item_code,
            subtype_weight: place.subtype_weight.to_i,
            dist_km:        dist_km,
            latitude:       place.latitude,
            longitude:      place.longitude
          }
        end

        matches.sort_by { |item| [item[:dist_km], item[:name]] }
      end
    end

# **************************************
    # Builds a cumulative spatial population matrix across +radii_km+
    # (default: 5, 10, 20, 60 km) around +target_geotag+ for populated
    # settlement (P) and administrative (A) records.
    #
    # @param target_geotag [Mtaani::GeoTag] target coordinate value object
    # @param radii_km [Array<Numeric>] cumulative distance thresholds in km
    # @return [Array<Hash>] ordered per-radius population summaries
    # @raise [Mtaani::MinorError] if +target_geotag+ or +radii_km+ is invalid
    # @raise [Mtaani::MajorError] if the DB file is missing or invalid
# **************************************
    def pop_matrix(target_geotag, radii_km: POP_MATRIX_RADII_KM)
      target = validate_geotag(target_geotag)
      radii  = normalize_radii(radii_km)

      Database.with_connection(db_path: @db_path, verify_schema: true) do
        rows = Mtaani::Place.populated_in_box(target.bounding_box(radii.last))
        aggregate_pop_matrix(rows, target, radii)
      end
    end

# **************************************
    # Returns populated +P.PPL*+ and +A.ADM3+ records within +radius_km+ of
    # +target_geotag+ as immutable {Mtaani::GeoPop} value objects.
    #
    # @param target_geotag [Mtaani::GeoTag] center coordinate value object
    # @param radius_km [Numeric, String] bounding radius in km (default: 60.0)
    # @return [Array<Mtaani::GeoPop>] qualifying population sources within +radius_km+
    # @raise [Mtaani::MinorError] if +target_geotag+ or +radius_km+ is invalid
    # @raise [Mtaani::MajorError] if the DB file is missing or invalid
# **************************************
    def pop_spatial(target_geotag, radius_km: MAX_ENVELOPE_KM)
      target = validate_geotag(target_geotag)
      radius = coerce_radius(radius_km)

      Database.with_connection(db_path: @db_path, verify_schema: true) do
        rows = Mtaani::Place.populated_in_box(target.bounding_box(radius))
        build_geo_pops(rows, target, radius)
      end
    end

# **************************************
    # Returns the nearest +P.PPL*+ or +A.ADM3+ record within +radius_km+ of
    # +target_geotag+ (including +population = 0+ records) as an immutable
    # {Mtaani::GeoPop}, or +nil+ when none falls inside +radius_km+.
    #
    # @param target_geotag [Mtaani::GeoTag] center coordinate value object
    # @param radius_km [Numeric, String] bounding radius in km (default: 15.0)
    # @return [Mtaani::GeoPop, nil]
    # @raise [Mtaani::MinorError] if +target_geotag+ or +radius_km+ is invalid
    # @raise [Mtaani::MajorError] if the DB file is missing or invalid
# **************************************
    def nearest_settlement(target_geotag, radius_km: DEFAULT_LOCAL_RADIUS_KM)
      target = validate_geotag(target_geotag)
      radius = coerce_radius(radius_km)

      Database.with_connection(db_path: @db_path, verify_schema: true) do
        rows    = Mtaani::Place.settlements_in_box(target.bounding_box(radius))
        nearest = nil

        each_within_radius(rows, target, radius) do |place, candidate_tag, dist_km|
          class_rank = place.populated? ? 0 : 1
          sort_key   = [dist_km, class_rank, place.name]
          if nearest.nil? || (sort_key <=> nearest[:sort_key]).negative?
            nearest = { place: place, geotag: candidate_tag, sort_key: sort_key }
          end
        end

        return nil if nearest.nil?

        place = nearest[:place]
        GeoPop.new(name: place.name, geotag: nearest[:geotag], population: place.population.to_i)
      end
    end

# **************************************
    # Counts +feature_class = 'S'+ (spot/structure) records within +radius_km+
    # for each {Mtaani::GeoTag} in +geotags+ using a single database session.
    #
    # @param geotags [Array<Mtaani::GeoTag>] target coordinates to inspect
    # @param radius_km [Numeric, String] bounding radius in km (default: 5.0)
    # @return [Hash{Mtaani::GeoTag => Integer}] count per requested GeoTag
    # @raise [Mtaani::MinorError] if +geotags+ or +radius_km+ is invalid
    # @raise [Mtaani::MajorError] if the DB file is missing or invalid
# **************************************
    def spot_counts_within(geotags, radius_km: SPOT_PROXY_RADIUS_KM)
      tags   = validate_geotag_list(geotags)
      radius = coerce_radius(radius_km)
      return {} if tags.empty?

      Database.with_connection(db_path: @db_path, verify_schema: true) do
        tags.each_with_object({}) do |tag, counts|
          rows        = Mtaani::Place.settlement_spots_in_box(tag.bounding_box(radius))
          counts[tag] = count_within_radius(rows, tag, radius)
        end
      end
    end

    private

# **************************************
    # Verifies that +target_geotag+ is a {Mtaani::GeoTag} value object.
# **************************************
    def validate_geotag(target_geotag)
      return target_geotag if target_geotag.is_a?(Mtaani::GeoTag)

      raise Mtaani::MinorError, "target_geotag must be a Mtaani::GeoTag (got #{target_geotag.class})"
    end

# **************************************
    # Verifies that +geotags+ is an Enumerable of {Mtaani::GeoTag} objects.
# **************************************
    def validate_geotag_list(geotags)
      unless geotags.is_a?(Enumerable) && !geotags.is_a?(String)
        raise Mtaani::MinorError, "geotags must be an Enumerable of Mtaani::GeoTag (got #{geotags.class})"
      end

      geotags.map { |tag| validate_geotag(tag) }
    end

# **************************************
    # Validates and coerces +raw_radius+ against +RADIUS_RANGE+.
# **************************************
    def coerce_radius(raw_radius)
      return DEFAULT_RADIUS_KM if raw_radius.nil? || (raw_radius.is_a?(String) && raw_radius.strip.empty?)

      coerce_float(raw_radius, RADIUS_RANGE, :radius_km, error_class: Mtaani::MinorError)
    end

# **************************************
# **************************************
    # Computes exact Haversine distance, filters to +radius_km+, marks ADM3/ADM4
    # records, and sorts ascending by distance then name.
# **************************************
    def filter_and_sort(rows, target, radius_km)
      matches = []
      each_within_radius(rows, target, radius_km) do |place, _candidate_tag, dist_km|
        matches << {
          is_admin_subdivision: admin_subdivision?(place.feature_class, place.feature_code),
          name:                 place.name,
          dist_km:              dist_km,
          elev_m:               place.elevation&.to_i,
          pop:                  place.population.to_i,
          code:                 place.item_code,
          admin3:               place.admin3_code,
          admin2:               place.admin2_name,
          admin1:               place.admin1_name,
          country_code:         place.country_code
        }
      end

      matches.sort_by { |item| [item[:dist_km], item[:name]] }
    end

# **************************************
    # True when the GeoNames feature represents an ADM3 or ADM4 boundary record.
# **************************************
    def admin_subdivision?(feature_class, feature_code)
      feature_class == ADMIN_CLASS && ADMIN_SUBDIVISION_CODES.include?(feature_code)
    end

# **************************************
    # Validates, coerces, deduplicates, and sorts cumulative radius thresholds.
# **************************************
    def normalize_radii(raw_radii)
      list = Array(raw_radii).map do |entry|
        coerce_float(entry, RADIUS_RANGE, :radius_km, error_class: Mtaani::MinorError)
      end.uniq.sort

      raise Mtaani::MinorError, "radii_km must contain at least one radius" if list.empty?

      list
    end

# **************************************
    # Buckets Haversine-filtered rows into cumulative radius summaries.
# **************************************
    def aggregate_pop_matrix(rows, target, radii)
      buckets = radii.map do |radius|
        {
          radius_km:     radius,
          rows_with_pop: 0,
          total_pop:     0,
          p_pop:         0,
          a_pop:         0,
          max_pop:       0,
          max_anchor:    "-"
        }
      end

      each_within_radius(rows, target, radii.last) do |place, _candidate_tag, dist_km|
        pop    = place.population.to_i
        anchor = "#{place.name} (#{format('%.2f', dist_km)} km)"

        buckets.each do |bucket|
          next unless dist_km <= bucket[:radius_km]

          bucket[:rows_with_pop] += 1
          bucket[:total_pop]     += pop
          bucket[:p_pop]         += pop if place.populated?
          bucket[:a_pop]         += pop if place.feature_class == ADMIN_CLASS

          if pop > bucket[:max_pop]
            bucket[:max_pop]    = pop
            bucket[:max_anchor] = anchor
          end
        end
      end

      buckets
    end

# **************************************
    # Filters candidate rows by exact Haversine +radius_km+ and maps them into
    # immutable {Mtaani::GeoPop} instances preserving +name+.
# **************************************
    def build_geo_pops(rows, target, radius_km)
      pops = []
      each_within_radius(rows, target, radius_km) do |place, candidate_tag, _dist_km|
        pops << GeoPop.new(name: place.name, geotag: candidate_tag, population: place.population.to_i)
      end
      pops
    end

# **************************************
    # Counts {Mtaani::Place} records falling within exact Haversine +radius_km+ of +target+.
# **************************************
    def count_within_radius(rows, target, radius_km)
      count = 0
      each_within_radius(rows, target, radius_km) { count += 1 }
      count
    end

# **************************************
    # Evaluates {Mtaani::Place#geotag}, filters by great-circle Haversine
    # +max_radius_km+, and yields +[place, candidate_tag, dist_km]+.
# **************************************
    def each_within_radius(rows, target, max_radius_km)
      rows.each do |place|
        candidate_tag = place.geotag
        dist_km       = target.distance_to(candidate_tag)
        next if dist_km > max_radius_km

        yield place, candidate_tag, dist_km
      end
    end

# **************************************
  end   # class
end  # module
