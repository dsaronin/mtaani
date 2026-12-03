# frozen_string_literal: true

require_relative "../lib/mtaani/error"

# **************************************
module Mtaani
# **************************************
  # Authoritative SQLite3 DDL definition for GeoNames lookup tables,
  # B-tree indexes, and the places_rtree R*Tree spatial virtual table.
# **************************************
  module Schema
# **************************************

    CORE_TABLES    = %w[countries admin1_regions admin2_divisions feature_codes pareto_whitelist places].freeze
    VIRTUAL_TABLES = %w[places_rtree].freeze
    ALL_RELATIONS  = (CORE_TABLES + VIRTUAL_TABLES).freeze

    module_function

    def create_all!(conn = ActiveRecord::Base.connection)
      create_tables!(conn)
      create_indexes!(conn)
      create_rtree!(conn)
      true
    end

    def create_tables!(conn = ActiveRecord::Base.connection)
      conn.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS countries (
          code      TEXT PRIMARY KEY NOT NULL,
          name      TEXT NOT NULL,
          geonameid INTEGER
        );
      SQL

      conn.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS admin1_regions (
          code         TEXT PRIMARY KEY NOT NULL,
          country_code TEXT NOT NULL,
          admin1_code  TEXT NOT NULL,
          name         TEXT NOT NULL,
          geonameid    INTEGER
        );
      SQL

      conn.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS admin2_divisions (
          code         TEXT PRIMARY KEY NOT NULL,
          country_code TEXT NOT NULL,
          admin1_code  TEXT NOT NULL,
          admin2_code  TEXT NOT NULL,
          name         TEXT NOT NULL,
          geonameid    INTEGER
        );
      SQL

      conn.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS feature_codes (
          code          TEXT PRIMARY KEY NOT NULL,
          feature_class TEXT NOT NULL,
          feature_code  TEXT NOT NULL,
          name          TEXT NOT NULL
        );
      SQL

      conn.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS pareto_whitelist (
          code TEXT PRIMARY KEY NOT NULL
        );
      SQL

      conn.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS places (
          geonameid        INTEGER PRIMARY KEY NOT NULL,
          name             TEXT NOT NULL,
          feature_class    TEXT NOT NULL,
          feature_code     TEXT NOT NULL,
          domain           INTEGER NOT NULL,
          country_code     TEXT NOT NULL,
          admin1_code      TEXT,
          admin2_code      TEXT,
          admin3_code      TEXT,
          population       INTEGER NOT NULL DEFAULT 0,
          popularity_count INTEGER NOT NULL DEFAULT 0,
          latitude         REAL NOT NULL,
          longitude        REAL NOT NULL,
          elevation        INTEGER
        );
      SQL
    end

    def create_indexes!(conn = ActiveRecord::Base.connection)
      conn.execute("CREATE INDEX IF NOT EXISTS idx_admin1_country_code ON admin1_regions (country_code, admin1_code);")
      conn.execute("CREATE INDEX IF NOT EXISTS idx_admin1_country_geonameid ON admin1_regions (country_code, geonameid);")
      conn.execute("CREATE INDEX IF NOT EXISTS idx_admin2_country_codes ON admin2_divisions (country_code, admin1_code, admin2_code);")
      conn.execute("CREATE INDEX IF NOT EXISTS idx_admin2_country_geonameid ON admin2_divisions (country_code, geonameid);")
      conn.execute("CREATE INDEX IF NOT EXISTS idx_places_country_codes ON places (country_code, admin1_code, admin2_code);")
      conn.execute("CREATE INDEX IF NOT EXISTS idx_places_domain_feature ON places (domain, feature_class, feature_code);")
    end

    def create_rtree!(conn = ActiveRecord::Base.connection)
      conn.execute(<<~SQL)
        CREATE VIRTUAL TABLE IF NOT EXISTS places_rtree USING rtree(
          id,
          min_lat,
          max_lat,
          min_lon,
          max_lon
        );
      SQL
    end

    def verify!(conn = ActiveRecord::Base.connection)
      existing = conn.select_values("SELECT name FROM sqlite_master WHERE type = 'table';")
      missing  = ALL_RELATIONS - existing
      raise Mtaani::MajorError, "Missing required database relations: #{missing.join(', ')}" unless missing.empty?

      integrity = conn.select_value("PRAGMA integrity_check;")
      raise Mtaani::MajorError, "SQLite integrity_check failed: #{integrity}" unless integrity == "ok"

      true
    end

# **************************************
  end   # module
end  # module
