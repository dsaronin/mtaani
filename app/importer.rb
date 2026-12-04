# frozen_string_literal: true

require "fileutils"
require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../lib/mtaani/error"
require_relative "../db/schema"
require_relative "importer/downloader"
require_relative "importer/loader"

# **************************************
module Mtaani
# **************************************
  # Top-level ingestion controller orchestrating offline GeoNames ETL builds
  # into an isolated SQLite3 staging database and atomic promotion to production.
  #
  # Sequential Pipeline Flow:
  # 1. Validate & normalize requested dataset codes (e.g., "US", "TZ", "allCountries").
  # 2. Download & unpack raw GeoNames archives into +staging_dir+ via +Importer::Downloader+.
  # 3. Create clean staging SQLite database and base tables (#prepare_staging).
  # 4. Stream TSV records in a single pass, resolve structural domain tiers, apply static whitelist/blacklist/popularity gates, and batch-insert via +Importer::Loader+. 
  # 5. Build B-tree indexes and +places_rtree+ spatial virtual table (#build_indexes).
  # 6. Verify required relations and SQLite +integrity_check+ (#validate_db).
  # 7. Disconnect active pool and atomically swap staging file over +target_db_path+ (#promote_staging).
  #
  # Class Parameters:
  # - +datasets+ [Array<String>, String] (required) GeoNames dataset identifiers to ingest.
  # - +staging_dir+ [String] (optional) workspace for raw archives and staging DB
  #   (default: +Environ.instance.staging_dir+).
  # - +target_db_path+ [String] (optional) destination production SQLite file path
  #   (default: +Environ.instance.db_path+).
  # - +force+ [Boolean] (optional) re-download cached GeoNames archives when true
  #   (default: +false+).
# **************************************
  class Importer
# **************************************

    attr_reader :datasets, :staging_dir, :target_db_path, :force

# **************************************
    # Normalizes and validates raw dataset identifiers into canonical GeoNames
    # dataset codes (uppercase ISO-3166 alpha-2 country codes or +"allCountries"+).
    #
    # @param raw_datasets [Array<String, Symbol>, String, Symbol] raw dataset inputs
    # @return [Array<String>] deduplicated, normalized dataset identifiers
    # @raise [Mtaani::MajorError] if empty or any identifier is malformed
# **************************************
    def self.validate_datasets(raw_datasets)
      tokens = Array(raw_datasets)
               .flat_map { |entry| entry.to_s.split(/[\s,]+/) }
               .map(&:strip)
               .reject(&:empty?)

      raise Mtaani::MajorError, "At least one dataset identifier is required" if tokens.empty?

      tokens.map { |token| normalize_dataset_token(token) }.uniq
    end

    # Normalizes a single dataset token or raises {Mtaani::MajorError}.
    #
    # @param token [String] single dataset token
    # @return [String] canonical dataset code
    def self.normalize_dataset_token(token)
      return Environ::ALL_COUNTRIES_DATASET if token.casecmp?(Environ::ALL_COUNTRIES_DATASET)

      upper = token.upcase
      return upper if Environ::ISO_ALPHA2_PATTERN.match?(upper)

      raise Mtaani::MajorError, "Invalid GeoNames dataset identifier: #{token.inspect}"
    end
    private_class_method :normalize_dataset_token

# **************************************
    # Initializes an ingestion controller configured for a single clean rebuild pass.
    #
    # @param datasets [Array<String>, String] GeoNames dataset codes (e.g., ["US", "TZ"])
    # @param staging_dir [String] directory for downloaded archives and staging SQLite build
    # @param target_db_path [String] final production SQLite database file path
    # @param force [Boolean] bypass cached downloads in +staging_dir+ when true
    # @raise [Mtaani::MajorError] if datasets or directory paths are invalid
# **************************************
    def initialize(datasets:, staging_dir: Environ.instance.staging_dir, target_db_path: Environ.instance.db_path, force: false)
      @datasets       = self.class.validate_datasets(datasets)
      @staging_dir    = validate_path!(staging_dir, "staging_dir")
      @target_db_path = validate_path!(target_db_path, "target_db_path")
      @force          = !!force
    end

# **************************************
    # Executes the full sequential ingestion workflow from download through atomic swap.
    #
    # @return [Hash] summary metrics of ingested datasets, row counts, target path, and elapsed seconds
    # @raise [Mtaani::MajorError] if download, build, verification, or swap fails
# **************************************
    def run
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Environ.log_info("Launching ingestion pipeline for datasets=#{@datasets.join(',')}")

      raw_files  = download_datasets
      staging_db = prepare_staging
      counts     = load_datasets(raw_files)
      build_indexes
      validate_db
      promoted_path = promote_staging

      elapsed_seconds = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).round(2)

      Environ.log_info(
        "Ingestion complete: target=#{promoted_path}, elapsed=#{elapsed_seconds}s, " \
        "countries=#{counts[:countries]}, admin1=#{counts[:admin1_regions]}, " \
        "admin2=#{counts[:admin2_divisions]}, feature_codes=#{counts[:feature_codes]}, " \
        "places=#{counts[:places]} (whitelist=#{counts[:admitted_whitelist]}, " \
        "special=#{counts[:admitted_special]}, popularity=#{counts[:admitted_popularity]}, " \
        "rejected_blacklist=#{counts[:rejected_blacklist]}, " \
        "rejected_unpopular=#{counts[:rejected_unpopular]})"
      )

      {
        datasets: @datasets.dup,
        staging_db: staging_db,
        target_db_path: promoted_path,
        counts: counts,
        elapsed_seconds: elapsed_seconds
      }
    end

# **************************************
    # Downloads and unpacks GeoNames archives for +datasets+ into +staging_dir+
    # via +Mtaani::Importer::Downloader+.
    #
    # @return [Hash] resolved local TSV file paths keyed by dataset/reference type
    # @raise [Mtaani::MajorError] if download or archive extraction fails
# **************************************
    def download_datasets
      Downloader.new(
        datasets: @datasets,
        staging_dir: @staging_dir,
        force: @force
      ).download_all
    end

# **************************************
    # Returns the full file path for the isolated staging SQLite database.
    #
    # @return [String] path inside +staging_dir+
# **************************************
    def staging_db_path
      File.join(@staging_dir, Environ::STAGING_DB_FILENAME)
    end

# **************************************
    # Creates a fresh staging SQLite database in +staging_dir+ with bulk-load PRAGMAs
    # and core schema tables (without indexes or R*Tree until bulk load completes).
    #
    # @return [String] path to the initialized staging SQLite database file
    # @raise [Mtaani::MajorError] if staging database initialization fails
# **************************************
    def prepare_staging
      db_file = staging_db_path
      Environ.log_info("Preparing clean staging database at #{db_file}")

      Database.disconnect!
      FileUtils.mkdir_p(@staging_dir)
      FileUtils.rm_f([db_file, "#{db_file}-wal", "#{db_file}-shm", "#{db_file}-journal"])

      conn = Database.connect!(db_path: db_file)
      Schema.create_tables!(conn)

      db_file
    rescue StandardError => e
      Database.disconnect!
      raise e if e.is_a?(Mtaani::MajorError)

      raise Mtaani::MajorError, "Failed to prepare staging database #{db_file}: #{e.message}"
    end

# **************************************
    # Streams unpacked TSV files and batch-inserts normalized records into the
    # staged SQLite database via +Mtaani::Importer::Loader+.
    #
    # @param raw_files [Hash] unpacked TSV file paths returned by {#download_datasets}
    # @return [Hash<Symbol, Integer>] inserted row counts per table
    # @raise [Mtaani::MajorError] if parsing or database insertion fails
# **************************************
    def load_datasets(raw_files)
      Loader.new(
        datasets: @datasets,
        raw_files: raw_files,
        conn: Database.connection
      ).load_all
    end

# **************************************
    # Builds secondary B-tree indexes, creates and populates the +places_rtree+
    # spatial virtual table from +places+, and runs +ANALYZE+ on the staged DB.
    #
    # @return [Boolean] true when all indexes and R*Tree entries are built
    # @raise [Mtaani::MajorError] if index or R*Tree creation fails
# **************************************
    def build_indexes
      conn = Database.connection
      Environ.log_info("Building B-tree indexes and populating places_rtree spatial index")

      conn.transaction do
        Schema.create_indexes!(conn)
        Schema.create_rtree!(conn)
        conn.execute("DELETE FROM places_rtree;")
        conn.execute(<<~SQL)
          INSERT INTO places_rtree (id, min_lat, max_lat, min_lon, max_lon)
          SELECT geonameid, latitude, latitude, longitude, longitude
          FROM places;
        SQL
      end

      conn.execute("ANALYZE;")
      true
    rescue StandardError => e
      raise e if e.is_a?(Mtaani::MajorError)

      raise Mtaani::MajorError, "Failed building indexes on staging database: #{e.message}"
    end

# **************************************
    # Verifies required relations, SQLite integrity, non-empty core datasets,
    # and 1:1 row parity between +places+ and +places_rtree+ before promotion.
    #
    # @return [Boolean] true when all schema and data invariants pass
    # @raise [Mtaani::MajorError] if any table is missing, corrupt, empty, or out of sync
# **************************************
    def validate_db
      conn = Database.connection
      Environ.log_info("Validating staged database schema, integrity, and spatial parity")

      Schema.verify!(conn)

      countries_count = conn.select_value("SELECT COUNT(*) FROM countries;").to_i
      raise Mtaani::MajorError, "Validation failed: countries table is empty" if countries_count <= 0

      codes_count = conn.select_value("SELECT COUNT(*) FROM feature_codes;").to_i
      raise Mtaani::MajorError, "Validation failed: feature_codes table is empty" if codes_count <= 0

      places_count = conn.select_value("SELECT COUNT(*) FROM places;").to_i
      raise Mtaani::MajorError, "Validation failed: places table is empty" if places_count <= 0

      rtree_count = conn.select_value("SELECT COUNT(*) FROM places_rtree;").to_i
      unless rtree_count == places_count
        raise Mtaani::MajorError, "Validation failed: places_rtree count (#{rtree_count}) != places count (#{places_count})"
      end

      Environ.log_info("Staging database validated (places=#{places_count}, countries=#{countries_count}, feature_codes=#{codes_count})")
      true
    rescue StandardError => e
      raise e if e.is_a?(Mtaani::MajorError)

      raise Mtaani::MajorError, "Database validation failed: #{e.message}"
    end

# **************************************
    # Checkpoints the staging WAL journal into the main database file,
    # disconnects active connections, removes stale target WAL/SHM sidecars,
    # and atomically moves the staging file over +target_db_path+.
    #
    # @return [String] promoted +target_db_path+
    # @raise [Mtaani::MajorError] if staging file is missing or atomic swap fails
# **************************************
    def promote_staging
      db_file = staging_db_path
      raise Mtaani::MajorError, "Staging database missing at #{db_file}" unless File.exist?(db_file)

      Environ.log_info("Promoting staging database #{db_file} -> #{@target_db_path}")

      if Database.connected?
        Database.connection.execute("PRAGMA wal_checkpoint(TRUNCATE);")
        Database.disconnect!
      end

      FileUtils.mkdir_p(File.dirname(@target_db_path))
      FileUtils.rm_f(["#{@target_db_path}-wal", "#{@target_db_path}-shm", "#{@target_db_path}-journal"])
      FileUtils.mv(db_file, @target_db_path)
      FileUtils.rm_f(["#{db_file}-wal", "#{db_file}-shm", "#{db_file}-journal"])

      @target_db_path
    rescue StandardError => e
      Database.disconnect!
      raise e if e.is_a?(Mtaani::MajorError)

      raise Mtaani::MajorError, "Failed to promote staging database to #{@target_db_path}: #{e.message}"
    end

    private

# **************************************
    # Validates that a directory or file path parameter is non-blank.
    #
    # @param value [Object] path value to validate
    # @param label [String] parameter name for error reporting
    # @return [String] stripped path string
    # @raise [Mtaani::MajorError] if blank
# **************************************
    def validate_path!(value, label)
      path = value.to_s.strip
      raise Mtaani::MajorError, "#{label} must not be blank" if path.empty?

      path
    end

# **************************************
  end   # class
end  # module
