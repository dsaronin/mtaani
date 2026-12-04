# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../lib/mtaani/geo_tag"
require_relative "../lib/mtaani/error"
require_relative "../db/schema"

# **************************************
module Mtaani
# **************************************
  # Read-only spatial proximity probe for empirical inspection of the MTAANI
  # SQLite3 GeoNames database. Queries +places_rtree+ within a Haversine radius
  # around a target {Mtaani::GeoTag} and resolves administrative context without
  # synthetic fallbacks.
  #
  # Class Parameters:
  # - +db_path+ [String] (optional) path to SQLite database file
  #   (default: +Environ.instance.db_path+).
  #
  # Usage:
  #   probe   = Mtaani::GeoProbe.new
  #   results = probe.probe(lat: -6.7689, lon: 39.2547, radius_km: 5.0)
# **************************************
  class GeoProbe
# **************************************
    include Environ::Coercion

    DEFAULT_RADIUS_KM          = Environ::Constants::DEFAULT_FEATURE_RADIUS_KM
    RADIUS_RANGE               = Environ::Constants::RADIUS_KM_RANGE
    POP_MATRIX_RADII_KM        = Environ::Constants::POP_MATRIX_RADII_KM
    POP_MATRIX_FEATURE_CLASSES = Environ::Constants::POP_MATRIX_FEATURE_CLASSES
    ADMIN_CLASS                = "A"
    SETTLEMENT_CLASS           = "P"
    ADMIN_SUBDIVISION_CODES    = %w[ADM3 ADM4].freeze
    HYDRO_CLASS             = "H"
    STREAM_CODE_PREFIX      = "STM%"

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
    # Returns all non-stream places within +radius_km+ of (+lat+, +lon+),
    # sorted ascending by great-circle distance.
    #
    # @param lat [Numeric, String] target WGS84 latitude
    # @param lon [Numeric, String] target WGS84 longitude
    # @param radius_km [Numeric, String] search radius in km (default: 5.0)
    # @return [Array<Hash>] matched rows with raw administrative values
    # @raise [Mtaani::MinorError] if coordinates or radius are invalid
    # @raise [Mtaani::MajorError] if the DB file is missing or invalid
# **************************************
    def probe(lat:, lon:, radius_km: DEFAULT_RADIUS_KM)
      target = GeoTag.new_from_raw(lat, lon)
      radius = coerce_radius(radius_km)

      raise Mtaani::MajorError, "Database file not found: #{@db_path}" unless File.exist?(@db_path)

      conn = Database.connect!(db_path: @db_path)
      Schema.verify!(conn)

      rows = fetch_candidates(conn, target.bounding_box(radius))
      filter_and_sort(rows, target, radius)
    rescue StandardError => e
      raise e if e.is_a?(Mtaani::MtaaniError)

      raise Mtaani::MajorError, "GeoProbe failed for #{@db_path}: #{e.message}"
    ensure
      Database.disconnect!
    end

# **************************************
    # Builds a cumulative spatial population matrix across +radii_km+
    # (default: 1, 5, 10, 20, 50 km) around (+lat+, +lon+) for populated
    # settlement (P) and administrative (A) records.
    #
    # @param lat [Numeric, String] target WGS84 latitude
    # @param lon [Numeric, String] target WGS84 longitude
    # @param radii_km [Array<Numeric>] cumulative distance thresholds in km
    # @return [Array<Hash>] ordered per-radius population summaries
    # @raise [Mtaani::MinorError] if coordinates or radii are invalid
    # @raise [Mtaani::MajorError] if the DB file is missing or invalid
# **************************************
    def pop_matrix(lat:, lon:, radii_km: POP_MATRIX_RADII_KM)
      target = GeoTag.new_from_raw(lat, lon)
      radii  = normalize_radii(radii_km)

      raise Mtaani::MajorError, "Database file not found: #{@db_path}" unless File.exist?(@db_path)

      conn = Database.connect!(db_path: @db_path)
      Schema.verify!(conn)

      rows = fetch_pop_candidates(conn, target.bounding_box(radii.last))
      aggregate_pop_matrix(rows, target, radii)
    rescue StandardError => e
      raise e if e.is_a?(Mtaani::MtaaniError)

      raise Mtaani::MajorError, "GeoProbe pop_matrix failed for #{@db_path}: #{e.message}"
    ensure
      Database.disconnect!
    end

    private

# **************************************
    # Validates and coerces +raw_radius+ against +RADIUS_RANGE+.
# **************************************
    def coerce_radius(raw_radius)
      return DEFAULT_RADIUS_KM if raw_radius.nil? || (raw_radius.is_a?(String) && raw_radius.strip.empty?)

      coerce_float(raw_radius, RADIUS_RANGE, :radius_km, error_class: Mtaani::MinorError)
    end

# **************************************
    # Queries +places_rtree+ and joins +places+, +admin1_regions+, and
    # +admin2_divisions+ within the target bounding box.
# **************************************
    def fetch_candidates(conn, bbox)
      sql = ActiveRecord::Base.sanitize_sql_array([<<~SQL, bbox[:max_lat], bbox[:min_lat], bbox[:max_lon], bbox[:min_lon], HYDRO_CLASS, STREAM_CODE_PREFIX])
        SELECT p.geonameid,
               p.name,
               p.feature_class,
               p.feature_code,
               p.country_code,
               p.admin3_code,
               p.population,
               p.latitude,
               p.longitude,
               p.elevation,
               a1.name AS admin1_name,
               a2.name AS admin2_name
        FROM places_rtree r
        INNER JOIN places p
          ON p.geonameid = r.id
        LEFT JOIN admin1_regions a1
          ON a1.country_code = p.country_code
         AND a1.admin1_code = p.admin1_code
        LEFT JOIN admin2_divisions a2
          ON a2.country_code = p.country_code
         AND a2.admin1_code = p.admin1_code
         AND a2.admin2_code = p.admin2_code
        WHERE r.min_lat <= ?
          AND r.max_lat >= ?
          AND r.min_lon <= ?
          AND r.max_lon >= ?
          AND NOT (p.feature_class = ? AND p.feature_code LIKE ?);
      SQL

      conn.select_all(sql).to_a
    end

# **************************************
    # Computes exact Haversine distance, filters to +radius_km+, marks ADM3/ADM4
    # records, and sorts ascending by distance then name.
# **************************************
    def filter_and_sort(rows, target, radius_km)
      matches = rows.each_with_object([]) do |row, acc|
        candidate_tag = GeoTag.new(lat: row["latitude"].to_f, lon: row["longitude"].to_f)
        dist_km       = target.distance_to(candidate_tag)
        next if dist_km > radius_km

        acc << {
          is_admin_subdivision: admin_subdivision?(row["feature_class"], row["feature_code"]),
          name:                 row["name"],
          dist_km:              dist_km,
          elev_m:               row["elevation"]&.to_i,
          pop:                  row["population"].to_i,
          code:                 "#{row['feature_class']}#{Environ::Constants::FEATURE_KEY_SEPARATOR}#{row['feature_code']}",
          admin3:               row["admin3_code"],
          admin2:               row["admin2_name"],
          admin1:               row["admin1_name"],
          country_code:         row["country_code"]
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
    # Queries +places_rtree+ and +places+ within the outer bounding box for
    # populated records matching +POP_MATRIX_FEATURE_CLASSES+.
# **************************************
    def fetch_pop_candidates(conn, bbox)
      placeholders = POP_MATRIX_FEATURE_CLASSES.map { "?" }.join(", ")
      sql = ActiveRecord::Base.sanitize_sql_array([<<~SQL, bbox[:max_lat], bbox[:min_lat], bbox[:max_lon], bbox[:min_lon], *POP_MATRIX_FEATURE_CLASSES])
        SELECT p.geonameid,
               p.name,
               p.feature_class,
               p.population,
               p.latitude,
               p.longitude
        FROM places_rtree r
        INNER JOIN places p
          ON p.geonameid = r.id
        WHERE r.min_lat <= ?
          AND r.max_lat >= ?
          AND r.min_lon <= ?
          AND r.max_lon >= ?
          AND p.population > 0
          AND p.feature_class IN (#{placeholders});
      SQL

      conn.select_all(sql).to_a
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

      rows.each do |row|
        candidate_tag = GeoTag.new(lat: row["latitude"].to_f, lon: row["longitude"].to_f)
        dist_km       = target.distance_to(candidate_tag)
        next if dist_km > radii.last

        pop     = row["population"].to_i
        f_class = row["feature_class"]
        anchor  = "#{row['name']} (#{format('%.2f', dist_km)} km)"

        buckets.each do |bucket|
          next unless dist_km <= bucket[:radius_km]

          bucket[:rows_with_pop] += 1
          bucket[:total_pop]     += pop
          bucket[:p_pop]         += pop if f_class == SETTLEMENT_CLASS
          bucket[:a_pop]         += pop if f_class == ADMIN_CLASS

          if pop > bucket[:max_pop]
            bucket[:max_pop]    = pop
            bucket[:max_anchor] = anchor
          end
        end
      end

      buckets
    end

# **************************************
  end   # class
end  # module
