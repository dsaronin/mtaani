# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../lib/mtaani/error"
require_relative "../db/schema"

# **************************************
module Mtaani
# **************************************
  # Read-only post-ingestion verification runner for the MTAANI SQLite3 GeoNames
  # database. Validates schema/indexes, SQLite integrity, non-empty core tables,
  # 1:1 +places+ / +places_rtree+ spatial parity, per-country domain distributions,
  # and administrative foreign-key joins.
  #
  # Class Parameters:
  # - +db_path+ [String] (optional) path to SQLite database file
  #   (default: +Environ.instance.db_path+).
  #
  # Usage:
  #   # 1. Instantiate verifier (no DB I/O)
  #   verifier = Mtaani::DbVerifier.new(db_path: "data/geonames.sqlite3")
  #
  #   # 2. Execute verification checks and collect summary report
  #   report = verifier.verify!
  #   # => {
  #   #      db_path: "data/geonames.sqlite3",
  #   #      size_mb: 138.04,
  #   #      verified: true,
  #   #      counts: { countries: 252, admin1_regions: 3865, ... },
  #   #      orphan_rtree_ids: 0,
  #   #      domain_breakdown: [...],
  #   #      anchor_checks: { total_places: 872604, matched_country: 872604, ... }
  #   #    }
# **************************************
  class DbVerifier
# **************************************

    CORE_TABLES = %w[
      countries
      admin1_regions
      admin2_divisions
      feature_codes
      places
      places_rtree
    ].freeze

    BYTES_PER_MEGABYTE = 1024.0 * 1024.0

    attr_reader :db_path

# **************************************
    # Initializes a database verifier bound to +db_path+.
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
    # Opens +db_path+, runs schema, integrity, spatial parity, and anchor-join
    # invariants, and returns a structured verification report.
    #
    # @return [Hash] verification metrics and breakdown tables
    # @raise [Mtaani::MajorError] if the DB file is missing or any invariant fails
# **************************************
    def verify!
      raise Mtaani::MajorError, "Database file not found: #{@db_path}" unless File.exist?(@db_path)

      conn = Database.connect!(db_path: @db_path)
      Schema.verify!(conn)

      counts           = fetch_relation_counts(conn)
      orphan_rtree_ids = count_orphan_rtree_ids(conn)
      assert_invariants!(counts, orphan_rtree_ids)

      {
        db_path:          @db_path,
        size_mb:          (File.size(@db_path) / BYTES_PER_MEGABYTE).round(2),
        verified:         true,
        counts:           counts,
        orphan_rtree_ids: orphan_rtree_ids,
        domain_breakdown: fetch_domain_breakdown(conn),
        anchor_checks:    fetch_anchor_checks(conn)
      }
    rescue StandardError => e
      raise e if e.is_a?(Mtaani::MajorError)

      raise Mtaani::MajorError, "Database verification failed for #{@db_path}: #{e.message}"
    ensure
      Database.disconnect!
    end

    private

# **************************************
    # Returns row counts keyed by symbol for all core relations.
# **************************************
    def fetch_relation_counts(conn)
      CORE_TABLES.each_with_object({}) do |table_name, acc|
        acc[table_name.to_sym] = conn.select_value("SELECT COUNT(*) FROM #{table_name};").to_i
      end
    end

# **************************************
    # Counts +places_rtree+ row IDs lacking a matching +places.geonameid+.
# **************************************
    def count_orphan_rtree_ids(conn)
      conn.select_value(<<~SQL).to_i
        SELECT COUNT(*) FROM places_rtree
        WHERE id NOT IN (SELECT geonameid FROM places);
      SQL
    end

# **************************************
    # Enforces non-empty core tables and strict 1:1 +places+ / +places_rtree+ parity.
# **************************************
    def assert_invariants!(counts, orphan_rtree_ids)
      CORE_TABLES.each do |table_name|
        cnt = counts.fetch(table_name.to_sym)
        raise Mtaani::MajorError, "Verification failed: #{table_name} table is empty" if cnt <= 0
      end

      unless counts[:places] == counts[:places_rtree]
        raise Mtaani::MajorError,
              "Verification failed: places_rtree (#{counts[:places_rtree]}) != places (#{counts[:places]})"
      end

      return if orphan_rtree_ids.zero?

      raise Mtaani::MajorError, "Verification failed: #{orphan_rtree_ids} orphan places_rtree IDs detected"
    end

# **************************************
    # Aggregates place counts, elevation coverage, and alternate-name coverage
    # grouped by +country_code+ and +domain+ tier.
# **************************************
    def fetch_domain_breakdown(conn)
      conn.select_all(<<~SQL).to_a
        SELECT country_code,
               domain,
               COUNT(*) AS count,
               SUM(CASE WHEN elevation IS NOT NULL THEN 1 ELSE 0 END) AS with_elevation,
               SUM(CASE WHEN popularity_count > 0 THEN 1 ELSE 0 END) AS with_alt_names
        FROM places
        GROUP BY country_code, domain
        ORDER BY country_code, domain;
      SQL
    end

# **************************************
    # Checks foreign-key join coverage from +places+ to +countries+,
    # +admin1_regions+, +admin2_divisions+, and +feature_codes+.
# **************************************
    def fetch_anchor_checks(conn)
      row = conn.select_one(<<~SQL)
        SELECT COUNT(*) AS total_places,
               COUNT(c.code) AS matched_country,
               COUNT(a1.code) AS matched_admin1,
               COUNT(a2.code) AS matched_admin2,
               COUNT(fc.code) AS matched_feature_code
        FROM places p
        LEFT JOIN countries c
          ON c.code = p.country_code
        LEFT JOIN admin1_regions a1
          ON a1.country_code = p.country_code
         AND a1.admin1_code = p.admin1_code
        LEFT JOIN admin2_divisions a2
          ON a2.country_code = p.country_code
         AND a2.admin1_code = p.admin1_code
         AND a2.admin2_code = p.admin2_code
        LEFT JOIN feature_codes fc
          ON fc.feature_class = p.feature_class
         AND fc.feature_code = p.feature_code;
      SQL

      row.transform_keys(&:to_sym).transform_values(&:to_i)
    end

# **************************************
  end   # class
end  # module
