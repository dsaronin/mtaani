# frozen_string_literal: true

require_relative "../../lib/mtaani/environ"
require_relative "../../lib/mtaani/database"
require_relative "../../lib/mtaani/error"

# **************************************
module Mtaani
  class Importer
# **************************************
    # Single-pass GeoNames TSV stream loader. Parses reference lookup tables and
    # place datasets, resolves structural domain tiers (0..5), applies static
    # {Environ::Weightings::BLACKLIST}, {Environ::Weightings::WHITELIST}, and
    # {Environ::POPULARITY_COUNT_CUTOFF} admission gates, and executes batched
    # SQLite inserts into the staging database.
    #
    # Class Parameters:
    # - +datasets+ [Array<String>] canonical dataset codes (e.g., ["US", "TZ"] or ["allCountries"]).
    # - +raw_files+ [Hash] +{ reference: Hash<Symbol, String>, datasets: Hash<String, String> }+.
    # - +conn+ [ActiveRecord::ConnectionAdapters::AbstractAdapter] target staging connection.
    #
    # Usage:
    #   # 1. Instantiate loader (pure initialization, no file or DB I/O)
    #   loader = Mtaani::Importer::Loader.new(
    #     datasets:  %w[US TZ],
    #     raw_files: manifest,
    #     conn:      staging_conn
    #   )
    #
    #   # 2. Execute single-pass transactional load
    #   counts = loader.load_all
    #   # => {
    #   #      countries: 252, admin1_regions: 3960, admin2_divisions: 46120,
    #   #      feature_codes: 680, places: 512430,
    #   #      admitted_whitelist: 498120, admitted_popularity: 14310,
    #   #      rejected_blacklist: 412890, rejected_unpopular: 1244297
    #   #    }
    #
    #   # 3. Inspect admission telemetry directly
    #   loader.admission_stats
# **************************************
    class Loader
# **************************************

      PLACE_COLS        = Environ::GEONAMES_PLACE_COLS
      COUNTRY_COLS      = Environ::GEONAMES_COUNTRY_COLS
      ADMIN_COLS        = Environ::GEONAMES_ADMIN_COLS
      FEATURE_CODE_COLS = Environ::GEONAMES_FEATURE_CODE_COLS

      PLACE_INSERT_COLUMNS = %w[
        geonameid name feature_class feature_code domain subtype_weight
        country_code admin1_code admin2_code admin3_code
        population popularity_count latitude longitude elevation
      ].freeze

      SPECIAL_CASE_HANDLERS = {
        "S.BLDG" => :civic_building?
      }.freeze

      attr_reader :datasets, :raw_files, :conn, :admission_stats

# **************************************
      # Initializes a single-pass TSV stream loader bound to a staging SQLite connection.
      # Performs no disk or database I/O.
      #
      # @param datasets [Array<String>] normalized dataset codes
      # @param raw_files [Hash] unpacked TSV file paths from {Importer::Downloader}
      # @param conn [ActiveRecord::ConnectionAdapters::AbstractAdapter] staging DB connection
# **************************************
      def initialize(datasets:, raw_files:, conn: Database.connection)
        @datasets          = Array(datasets)
        @raw_files         = raw_files || {}
        @conn              = conn
        @admission_stats   = fresh_admission_stats
      end

# **************************************
      # Loads all reference lookup tables and requested place datasets inside
      # a single SQLite transaction.
      #
      # @return [Hash<Symbol, Integer>] inserted row counts per table and admission telemetry
      # @raise [Mtaani::MajorError] if required TSV files are missing or malformed
# **************************************
      def load_all
        reference     = fetch_manifest_section(:reference)
        dataset_files = fetch_manifest_section(:datasets)
        @admission_stats = fresh_admission_stats

        counts = {}
        @conn.transaction do
          counts[:countries]        = load_countries(reference.fetch(:countries))
          counts[:admin1_regions]   = load_admin1(reference.fetch(:admin1))
          counts[:admin2_divisions] = load_admin2(reference.fetch(:admin2))
          counts[:feature_codes]    = load_feature_codes(reference.fetch(:feature_codes))
          counts[:places]           = load_places(dataset_files)
        end

        counts.merge(@admission_stats)
      rescue KeyError => e
        raise Mtaani::MajorError, "Incomplete raw_files manifest: #{e.message}"
      rescue StandardError => e
        raise e if e.is_a?(Mtaani::MajorError)

        raise Mtaani::MajorError, "Failed loading GeoNames TSV data: #{e.message}"
      end

      private

# **************************************
      # Fetches a required top-level section from +@raw_files+.
# **************************************
      def fetch_manifest_section(key)
        @raw_files.fetch(key) do
          raise Mtaani::MajorError, "Missing :#{key} paths in raw_files"
        end
      end

# **************************************
      # Returns a zeroed admission/rejection telemetry hash.
# **************************************
      def fresh_admission_stats
        {
          admitted_whitelist:  0,
          admitted_special:    0,
          admitted_popularity: 0,
          rejected_blacklist:  0,
          rejected_unpopular:  0
        }
      end

# **************************************
      # Parses +countryInfo.txt+ and inserts rows into +countries+.
# **************************************
      def load_countries(file_path)
        rows = []
        each_tsv_line(file_path, skip_comments: true) do |cols|
          code = cols[COUNTRY_COLS[:iso]].to_s.strip.upcase
          name = cols[COUNTRY_COLS[:name]].to_s.strip
          next if code.empty? || name.empty?

          geonameid = parse_optional_int(cols[COUNTRY_COLS[:geoname_id]])
          rows << [code, name, geonameid]
        end

        batch_insert("countries", %w[code name geonameid], rows)
      end

# **************************************
      # Parses +admin1CodesASCII.txt+ and inserts rows into +admin1_regions+.
# **************************************
      def load_admin1(file_path)
        rows = []
        each_tsv_line(file_path) do |cols|
          raw_code = cols[ADMIN_COLS[:code]].to_s.strip.upcase
          name     = cols[ADMIN_COLS[:name]].to_s.strip
          parts    = raw_code.split(Environ::FEATURE_KEY_SEPARATOR)
          next unless parts.size == 2 && !name.empty?

          country_code, admin1_code = parts
          geonameid = parse_optional_int(cols[ADMIN_COLS[:geoname_id]])
          rows << [raw_code, country_code, admin1_code, name, geonameid]
        end

        batch_insert("admin1_regions", %w[code country_code admin1_code name geonameid], rows)
      end

# **************************************
      # Parses +admin2Codes.txt+ and inserts rows into +admin2_divisions+.
# **************************************
      def load_admin2(file_path)
        rows = []
        each_tsv_line(file_path) do |cols|
          raw_code = cols[ADMIN_COLS[:code]].to_s.strip.upcase
          name     = cols[ADMIN_COLS[:name]].to_s.strip
          parts    = raw_code.split(Environ::FEATURE_KEY_SEPARATOR)
          next unless parts.size == 3 && !name.empty?

          country_code, admin1_code, admin2_code = parts
          geonameid = parse_optional_int(cols[ADMIN_COLS[:geoname_id]])
          rows << [raw_code, country_code, admin1_code, admin2_code, name, geonameid]
        end

        batch_insert("admin2_divisions", %w[code country_code admin1_code admin2_code name geonameid], rows)
      end

# **************************************
      # Parses +featureCodes_en.txt+ and inserts rows into +feature_codes+.
# **************************************
      def load_feature_codes(file_path)
        rows = []
        each_tsv_line(file_path) do |cols|
          raw_code = cols[FEATURE_CODE_COLS[:code]].to_s.strip
          name     = cols[FEATURE_CODE_COLS[:name]].to_s.strip
          next if raw_code.empty? || raw_code.casecmp?("null") || name.empty?

          parts = raw_code.split(Environ::FEATURE_KEY_SEPARATOR)
          next unless parts.size == 2

          f_class = parts[0].upcase
          f_code  = parts[1].upcase
          code    = composite_feature_key(f_class, f_code)

          rows << [code, f_class, f_code, name]
        end

        batch_insert("feature_codes", %w[code feature_class feature_code name], rows)
      end

# **************************************
      # Streams all dataset place TSV files in +dataset_files+ and inserts admitted
      # records into +places+.
# **************************************
      def load_places(dataset_files)
        total_inserted = 0

        @datasets.each do |dataset_code|
          file_path = dataset_files.fetch(dataset_code) do
            raise Mtaani::MajorError, "Missing TSV file path for dataset #{dataset_code}"
          end

          Environ.log_info("Loading places from #{file_path}")
          total_inserted += stream_place_file(file_path)
        end

        total_inserted
      end

# **************************************
      # Streams a single place TSV file in batches of +Environ::INGEST_BATCH_SIZE+.
# **************************************
      def stream_place_file(file_path)
        inserted = 0
        batch    = []

        each_tsv_line(file_path) do |cols|
          record = build_place_row(cols)
          next unless record

          batch << record
          if batch.size >= Environ::INGEST_BATCH_SIZE
            inserted += batch_insert("places", PLACE_INSERT_COLUMNS, batch)
            batch.clear
          end
        end

        inserted += batch_insert("places", PLACE_INSERT_COLUMNS, batch) unless batch.empty?
        inserted
      end

# **************************************
      # Transforms a 19-column GeoNames place row into a validated SQLite tuple,
      # or returns +nil+ when validation, country scope, or admission gates reject it.
# **************************************
      def build_place_row(cols)
        geonameid = parse_valid_geonameid(cols)
        return nil unless geonameid

        name = extract_place_name(cols)
        return nil unless name

        coords = parse_valid_coordinates(cols)
        return nil unless coords

        f_class, f_code, country_code = extract_classification(cols)
        return nil unless f_class && f_code

        domain           = Environ::Weightings.domain_tier_for(f_class)
        n_key            = composite_feature_key(f_class, f_code)
        popularity_count = count_alternate_names(cols[PLACE_COLS[:alternate_names]])
        return nil unless admit_place?(n_key, domain, popularity_count, cols)

        subtype_weight = Environ::Weightings::SUBTYPE_WEIGHTS.fetch(n_key, 0)
        assemble_place_tuple(
          cols, geonameid, name, f_class, f_code, domain, subtype_weight,
          country_code, popularity_count, coords
        )
      end

# **************************************
      # Applies blacklist, special-case handlers, whitelist, and popularity gates.
# **************************************
      def admit_place?(n_key, domain, popularity_count, cols)
        if domain == Environ::Weightings::DOMAIN_TIER_BY_KEY[:irrelevant] || Environ::Weightings::BLACKLIST[n_key]
          @admission_stats[:rejected_blacklist] += 1
          return false
        end

        handler = SPECIAL_CASE_HANDLERS[n_key]
        if handler && send(handler, cols)
          @admission_stats[:admitted_special] += 1
          return true
        end

        if Environ::Weightings::WHITELIST[n_key]
          @admission_stats[:admitted_whitelist] += 1
          return true
        end

        if popularity_count >= Environ::POPULARITY_COUNT_CUTOFF
          @admission_stats[:admitted_popularity] += 1
          return true
        end

        @admission_stats[:rejected_unpopular] += 1
        false
      end

# **************************************
      # Matches municipal seat buildings across name and ascii_name.
# **************************************
      def civic_building?(cols)
        name       = cols[PLACE_COLS[:name]].to_s
        ascii_name = cols[PLACE_COLS[:ascii_name]].to_s
        pattern    = Environ::Weightings::CIVIC_BUILDING_PATTERN

        pattern.match?(name) || pattern.match?(ascii_name)
      end

# **************************************
      # Builds the 15-element SQLite insert array for an admitted place record.
# **************************************
      def assemble_place_tuple(cols, geonameid, name, f_class, f_code, domain, subtype_weight, country_code, popularity_count, coords)
        admin1_code = normalize_optional_code(cols[PLACE_COLS[:admin1_code]])
        admin2_code = normalize_optional_code(cols[PLACE_COLS[:admin2_code]])
        admin3_code = normalize_optional_code(cols[PLACE_COLS[:admin3_code]])
        population  = [parse_optional_int(cols[PLACE_COLS[:population]]) || 0, 0].max
        elevation   = parse_elevation(cols)
        lat, lon    = coords

        [
          geonameid, name, f_class, f_code, domain, subtype_weight,
          country_code, admin1_code, admin2_code, admin3_code,
          population, popularity_count, lat, lon, elevation
        ]
      end

# **************************************
      # Parses positive integer +geonameid+ or returns +nil+.
# **************************************
      def parse_valid_geonameid(cols)
        geonameid = parse_optional_int(cols[PLACE_COLS[:geoname_id]])
        geonameid && geonameid > 0 ? geonameid : nil
      end

# **************************************
      # Extracts primary +name+ with +ascii_name+ fallback, or returns +nil+.
# **************************************
      def extract_place_name(cols)
        name = cols[PLACE_COLS[:name]].to_s.strip
        name = cols[PLACE_COLS[:ascii_name]].to_s.strip if name.empty?
        name.empty? ? nil : name
      end

# **************************************
      # Parses and bounds-checks +[latitude, longitude]+, or returns +nil+.
# **************************************
      def parse_valid_coordinates(cols)
        lat_str = cols[PLACE_COLS[:latitude]].to_s.strip
        lon_str = cols[PLACE_COLS[:longitude]].to_s.strip
        return nil if lat_str.empty? || lon_str.empty?

        lat = Float(lat_str, exception: false)
        lon = Float(lon_str, exception: false)
        return nil unless lat && lon && Environ::LAT_RANGE.cover?(lat) && Environ::LON_RANGE.cover?(lon)

        [lat, lon]
      end

# **************************************
      # Extracts normalized +[feature_class, feature_code, country_code]+.
# **************************************
      def extract_classification(cols)
        f_class      = cols[PLACE_COLS[:feature_class]].to_s.strip.upcase
        f_code       = cols[PLACE_COLS[:feature_code]].to_s.strip.upcase
        country_code = cols[PLACE_COLS[:country_code]].to_s.strip.upcase
        return [nil, nil, nil] if f_class.empty? || f_code.empty? || country_code.empty?

        [f_class, f_code, country_code]
      end

# **************************************
      # Counts comma-delimited entries in GeoNames +alternatenames+.
# **************************************
      def count_alternate_names(raw_alt)
        str = raw_alt.to_s.strip
        return 0 if str.empty?

        str.count(Environ::ALT_NAME_DELIMITER) + 1
      end

# **************************************
      # Resolves integer elevation preferring +dem+ with +elevation+ fallback,
      # normalizing sentinel values (<= ELEVATION_SENTINEL) to nil.
# **************************************
      def parse_elevation(cols)
        normalize_elevation(parse_optional_int(cols[PLACE_COLS[:dem]])) ||
          normalize_elevation(parse_optional_int(cols[PLACE_COLS[:elevation]]))
      end

      def normalize_elevation(value)
        return nil if value.nil? || value <= Environ::ELEVATION_SENTINEL

        value
      end

# **************************************
      # Formats a canonical +"<feature_class>.<feature_code>"+ lookup key.
# **************************************
      def composite_feature_key(feature_class, feature_code)
        "#{feature_class}#{Environ::FEATURE_KEY_SEPARATOR}#{feature_code}"
      end

# **************************************
      # Yields tab-split columns for each non-empty line in +file_path+.
# **************************************
      def each_tsv_line(file_path, skip_comments: false)
        raise Mtaani::MajorError, "TSV file not found: #{file_path}" unless File.exist?(file_path)

        File.foreach(file_path, encoding: Environ::TSV_ENCODING) do |line|
          line.chomp!
          next if line.empty?
          next if skip_comments && line.start_with?("#")

          yield line.split(Environ::TSV_FIELD_SEPARATOR, -1)
        end
      end

# **************************************
      # Executes multi-row +INSERT OR REPLACE+ batches using safely quoted literals.
# **************************************
      def batch_insert(table, columns, rows)
        return 0 if rows.empty?

        col_list = columns.join(", ")
        inserted = 0

        rows.each_slice(Environ::INGEST_BATCH_SIZE) do |slice|
          values_sql = slice.map do |row|
            quoted = row.map { |val| @conn.quote(val) }.join(", ")
            "(#{quoted})"
          end.join(", ")

          @conn.execute("INSERT OR REPLACE INTO #{table} (#{col_list}) VALUES #{values_sql};")
          inserted += slice.size
        end

        inserted
      end

      def parse_optional_int(raw)
        str = raw.to_s.strip
        return nil if str.empty?

        Integer(str, 10, exception: false)
      end

      def normalize_optional_code(raw)
        str = raw.to_s.strip.upcase
        str.empty? ? nil : str
      end

# **************************************
    end   # class
  end   # class
end  # module
