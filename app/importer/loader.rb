# frozen_string_literal: true

require_relative "../../lib/mtaani/environ"
require_relative "../../lib/mtaani/database"
require_relative "../../lib/mtaani/error"

# **************************************
module Mtaani
  class Importer
# **************************************
    # Streams unpacked GeoNames reference and place TSV payloads, normalizes
    # fields, classifies +noise_tier+ and +priority_weight+, and executes
    # batched SQLite inserts into the staged database.
    #
    # Class Parameters:
    # - +datasets+ [Array<String>] canonical dataset codes (e.g., ["US", "TZ"]).
    # - +raw_files+ [Hash] +{ reference: Hash<Symbol, String>, datasets: Hash<String, String> }+.
    # - +conn+ [ActiveRecord::ConnectionAdapters::AbstractAdapter] target staging connection.
# **************************************
    class Loader
# **************************************

      attr_reader :datasets, :raw_files, :conn

# **************************************
      # Initializes a TSV stream loader bound to a staging SQLite connection.
      #
      # @param datasets [Array<String>] normalized dataset codes
      # @param raw_files [Hash] unpacked TSV file paths from {Importer::Downloader}
      # @param conn [ActiveRecord::ConnectionAdapters::AbstractAdapter] staging DB connection
# **************************************
      def initialize(datasets:, raw_files:, conn: Database.connection)
        @datasets          = Array(datasets)
        @raw_files         = raw_files || {}
        @conn              = conn
        @all_countries     = @datasets.include?(Environ::ALL_COUNTRIES_DATASET)
        @allowed_countries = @datasets.each_with_object({}) { |code, acc| acc[code] = true }
      end

# **************************************
      # Loads all reference lookup tables and requested place datasets inside
      # a single SQLite transaction.
      #
      # @return [Hash<Symbol, Integer>] inserted row counts per table
      # @raise [Mtaani::MajorError] if required TSV files are missing or malformed
# **************************************
      def load_all
        reference = @raw_files.fetch(:reference) do
          raise Mtaani::MajorError, "Missing :reference paths in raw_files"
        end
        dataset_files = @raw_files.fetch(:datasets) do
          raise Mtaani::MajorError, "Missing :datasets paths in raw_files"
        end

        counts = {}
        @conn.transaction do
          counts[:countries]        = load_countries(reference.fetch(:countries))
          counts[:admin1_regions]   = load_admin1(reference.fetch(:admin1))
          counts[:admin2_divisions] = load_admin2(reference.fetch(:admin2))
          counts[:feature_codes]    = load_feature_codes(reference.fetch(:feature_codes))
          counts[:places]           = load_places(dataset_files)
        end

        counts
      rescue KeyError => e
        raise Mtaani::MajorError, "Incomplete raw_files manifest: #{e.message}"
      rescue StandardError => e
        raise e if e.is_a?(Mtaani::MajorError)

        raise Mtaani::MajorError, "Failed loading GeoNames TSV data: #{e.message}"
      end

# **************************************
      # Classifies a GeoNames feature class/code and optional population into a
      # numeric +noise_tier+ (0..4) matching {Environ::NOISE_TIERS}.
      #
      # @param feature_class [String] GeoNames single-letter feature class
      # @param feature_code [String] GeoNames feature code
      # @param population [Integer] settlement or feature population
      # @return [Integer] noise tier level (0..4)
# **************************************
      def self.classify_noise_tier(feature_class, feature_code, population = 0)
        composite = "#{feature_class}.#{feature_code}"
        return Environ::NOISE_TIER_BY_KEY[:none] if Environ::MINIMAL_EXCLUDED_CODES.include?(composite)

        if feature_class == Environ::POPULATED_CLASS
          return Environ::NOISE_TIER_BY_KEY[:major]    if Environ::MAJOR_FEATURE_CODES.include?(composite) || population >= Environ::MAJOR_POPULATION_THRESHOLD
          return Environ::NOISE_TIER_BY_KEY[:notable]  if Environ::NOTABLE_FEATURE_CODES.include?(composite) || population >= Environ::NOTABLE_POPULATION_THRESHOLD
          return Environ::NOISE_TIER_BY_KEY[:standard] if population >= Environ::STANDARD_POPULATION_THRESHOLD

          return Environ::NOISE_TIER_BY_KEY[:minimal]
        end

        return Environ::NOISE_TIER_BY_KEY[:major]    if Environ::MAJOR_FEATURE_CODES.include?(composite)
        return Environ::NOISE_TIER_BY_KEY[:notable]  if Environ::NOTABLE_FEATURE_CODES.include?(composite)
        return Environ::NOISE_TIER_BY_KEY[:standard] if Environ::STANDARD_FEATURE_CLASSES.include?(feature_class)

        Environ::NOISE_TIER_BY_KEY[:minimal]
      end

# **************************************
      # Resolves ranking +priority_weight+ for a GeoNames feature class and code
      # from {Environ::FEATURE_PRIORITY_WEIGHTS}.
      #
      # @param feature_class [String] GeoNames single-letter feature class
      # @param feature_code [String] GeoNames feature code
      # @return [Integer] priority weight
# **************************************
      def self.classify_priority_weight(feature_class, feature_code)
        composite = "#{feature_class}.#{feature_code}"
        weights   = Environ::FEATURE_PRIORITY_WEIGHTS

        return weights[composite]               if weights.key?(composite)
        return weights[feature_class]           if weights.key?(feature_class)
        return Environ::POPULATED_BASE_WEIGHT   if feature_class == Environ::POPULATED_CLASS

        Environ::DEFAULT_FEATURE_WEIGHT
      end

      private

# **************************************
      # Parses +countryInfo.txt+ and inserts rows into +countries+.
# **************************************
      def load_countries(file_path)
        rows = []
        each_tsv_line(file_path, skip_comments: true) do |cols|
          code = cols[0].to_s.strip.upcase
          name = cols[4].to_s.strip
          next if code.empty? || name.empty?

          geonameid = parse_optional_int(cols[16])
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
          raw_code = cols[0].to_s.strip.upcase
          name     = cols[1].to_s.strip
          parts    = raw_code.split(".")
          next unless parts.size == 2 && !name.empty?

          country_code, admin1_code = parts
          geonameid = parse_optional_int(cols[3])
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
          raw_code = cols[0].to_s.strip.upcase
          name     = cols[1].to_s.strip
          parts    = raw_code.split(".")
          next unless parts.size == 3 && !name.empty?

          country_code, admin1_code, admin2_code = parts
          geonameid = parse_optional_int(cols[3])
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
          raw_code = cols[0].to_s.strip
          name     = cols[1].to_s.strip
          next if raw_code.empty? || raw_code.casecmp?("null") || name.empty?

          parts = raw_code.split(".")
          next unless parts.size == 2

          f_class = parts[0].upcase
          f_code  = parts[1].upcase
          code    = "#{f_class}.#{f_code}"
          tier    = self.class.classify_noise_tier(f_class, f_code, 0)
          weight  = self.class.classify_priority_weight(f_class, f_code)

          rows << [code, f_class, f_code, name, tier, weight]
        end

        batch_insert("feature_codes", %w[code feature_class feature_code name noise_tier priority_weight], rows)
      end

# **************************************
      # Streams all dataset place TSV files in +dataset_files+ and inserts into +places+.
# **************************************
      def load_places(dataset_files)
        columns = %w[
          geonameid name feature_class feature_code noise_tier priority_weight
          country_code admin1_code admin2_code population latitude longitude
        ]
        total_inserted = 0

        @datasets.each do |dataset_code|
          file_path = dataset_files.fetch(dataset_code) do
            raise Mtaani::MajorError, "Missing TSV file path for dataset #{dataset_code}"
          end

          Environ.log_info("Loading places from #{file_path}")
          batch = []

          each_tsv_line(file_path) do |cols|
            record = build_place_row(cols)
            next unless record

            batch << record
            if batch.size >= Environ::INGEST_BATCH_SIZE
              total_inserted += batch_insert("places", columns, batch)
              batch.clear
            end
          end

          total_inserted += batch_insert("places", columns, batch) unless batch.empty?
        end

        total_inserted
      end

# **************************************
      # Transforms a 19-column GeoNames place row into a validated SQLite tuple,
      # or returns +nil+ when required fields or country filters exclude the row.
# **************************************
      def build_place_row(cols)
        geonameid = parse_optional_int(cols[0])
        return nil unless geonameid && geonameid > 0

        name = cols[1].to_s.strip
        name = cols[2].to_s.strip if name.empty?
        return nil if name.empty?

        lat_str = cols[4].to_s.strip
        lon_str = cols[5].to_s.strip
        return nil if lat_str.empty? || lon_str.empty?

        lat = Float(lat_str, exception: false)
        lon = Float(lon_str, exception: false)
        return nil unless lat && lon && Environ::LAT_RANGE.cover?(lat) && Environ::LON_RANGE.cover?(lon)

        f_class      = cols[6].to_s.strip.upcase
        f_code       = cols[7].to_s.strip.upcase
        country_code = cols[8].to_s.strip.upcase
        return nil if f_class.empty? || f_code.empty? || country_code.empty?
        return nil unless @all_countries || @allowed_countries.key?(country_code)

        admin1_code = normalize_optional_code(cols[10])
        admin2_code = normalize_optional_code(cols[11])
        population  = [parse_optional_int(cols[14]) || 0, 0].max
        noise_tier  = self.class.classify_noise_tier(f_class, f_code, population)
        weight      = self.class.classify_priority_weight(f_class, f_code)

        [
          geonameid, name, f_class, f_code, noise_tier, weight,
          country_code, admin1_code, admin2_code, population, lat, lon
        ]
      end

# **************************************
      # Yields tab-split columns for each non-empty line in +file_path+.
# **************************************
      def each_tsv_line(file_path, skip_comments: false)
        raise Mtaani::MajorError, "TSV file not found: #{file_path}" unless File.exist?(file_path)

        File.foreach(file_path, encoding: "UTF-8") do |line|
          line.chomp!
          next if line.empty?
          next if skip_comments && line.start_with?("#")

          yield line.split("\t", -1)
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
