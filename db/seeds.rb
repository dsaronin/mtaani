# frozen_string_literal: true

require "yaml"
require_relative "../lib/mtaani/database"
require_relative "schema"

# **************************************
module Mtaani
# **************************************
  # Idempotent GeoNames fixture loader for development and verification tests.
  # Reads structured YAML fixtures (default: +db/seeds/places.yml+), upserts
  # parent lookup tables and +places+, and synchronizes +places_rtree+.
# **************************************
  module Seeds
# **************************************

    DEFAULT_SEED_FILE = File.expand_path("seeds/places.yml", __dir__).freeze

    module_function

    # Loads seed records into the active ActiveRecord connection inside a
    # single transaction. Safe to invoke repeatedly.
    #
    # @param yaml_path [String] path to seed YAML fixture
    # @param conn [ActiveRecord::ConnectionAdapters::AbstractAdapter]
    # @return [Hash{Symbol => Integer}] counts of loaded records per table
    def load!(yaml_path: DEFAULT_SEED_FILE, conn: ActiveRecord::Base.connection)
      Schema.create_all!(conn)
      data = YAML.safe_load_file(yaml_path, permitted_classes: [], aliases: false) || {}

      countries        = data.fetch("countries", [])
      admin1_regions   = data.fetch("admin1_regions", [])
      admin2_divisions = data.fetch("admin2_divisions", [])
      feature_codes    = data.fetch("feature_codes", [])
      places           = data.fetch("places", [])

      conn.transaction do
        upsert_countries!(conn, countries)
        upsert_admin1!(conn, admin1_regions)
        upsert_admin2!(conn, admin2_divisions)
        upsert_feature_codes!(conn, feature_codes)
        upsert_places!(conn, places)
      end

      {
        countries: countries.size,
        admin1_regions: admin1_regions.size,
        admin2_divisions: admin2_divisions.size,
        feature_codes: feature_codes.size,
        places: places.size
      }
    end

    def upsert_countries!(conn, rows)
      rows.each do |row|
        sql = ActiveRecord::Base.sanitize_sql_array([
          "INSERT OR REPLACE INTO countries (code, name, geonameid) VALUES (?, ?, ?);",
          row.fetch("code"),
          row.fetch("name"),
          row["geonameid"]
        ])
        conn.execute(sql)
      end
    end

    def upsert_admin1!(conn, rows)
      rows.each do |row|
        sql = ActiveRecord::Base.sanitize_sql_array([
          "INSERT OR REPLACE INTO admin1_regions (code, country_code, admin1_code, name, geonameid) " \
          "VALUES (?, ?, ?, ?, ?);",
          row.fetch("code"),
          row.fetch("country_code"),
          row.fetch("admin1_code"),
          row.fetch("name"),
          row["geonameid"]
        ])
        conn.execute(sql)
      end
    end

    def upsert_admin2!(conn, rows)
      rows.each do |row|
        sql = ActiveRecord::Base.sanitize_sql_array([
          "INSERT OR REPLACE INTO admin2_divisions (code, country_code, admin1_code, admin2_code, name, geonameid) " \
          "VALUES (?, ?, ?, ?, ?, ?);",
          row.fetch("code"),
          row.fetch("country_code"),
          row.fetch("admin1_code"),
          row.fetch("admin2_code"),
          row.fetch("name"),
          row["geonameid"]
        ])
        conn.execute(sql)
      end
    end

def upsert_feature_codes!(conn, rows)
      rows.each do |row|
        sql = ActiveRecord::Base.sanitize_sql_array([
          "INSERT OR REPLACE INTO feature_codes " \
          "(code, feature_class, feature_code, name) " \
          "VALUES (?, ?, ?, ?);",
          row.fetch("code"),
          row.fetch("feature_class"),
          row.fetch("feature_code"),
          row.fetch("name")
        ])
        conn.execute(sql)
      end
    end

    def upsert_places!(conn, rows)
      rows.each do |row|
        geonameid = row.fetch("geonameid")
        f_class   = row.fetch("feature_class")
        f_code    = row.fetch("feature_code")
        n_key     = "#{f_class}.#{f_code}"
        domain    = row.fetch("domain") { Environ::Weightings.domain_tier_for(f_class) }
        weight    = row.fetch("subtype_weight") { Environ::Weightings::SUBTYPE_WEIGHTS.fetch(n_key, 0) }
        lat       = row.fetch("latitude").to_f
        lon       = row.fetch("longitude").to_f

        place_sql = ActiveRecord::Base.sanitize_sql_array([
          "INSERT OR REPLACE INTO places " \
          "(geonameid, name, feature_class, feature_code, domain, subtype_weight, " \
          "country_code, admin1_code, admin2_code, population, latitude, longitude) " \
          "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);",
          geonameid,
          row.fetch("name"),
          f_class,
          f_code,
          domain,
          weight,
          row.fetch("country_code"),
          row["admin1_code"],
          row["admin2_code"],
          row.fetch("population", 0),
          lat,
          lon
        ])
        conn.execute(place_sql)

        rtree_sql = ActiveRecord::Base.sanitize_sql_array([
          "INSERT OR REPLACE INTO places_rtree (id, min_lat, max_lat, min_lon, max_lon) " \
          "VALUES (?, ?, ?, ?, ?);",
          geonameid,
          lat,
          lat,
          lon,
          lon
        ])
        conn.execute(rtree_sql)
      end
    end

# **************************************
  end   # module
end  # module

if __FILE__ == $PROGRAM_NAME
  require_relative "../config/boot"
  Mtaani::Database.connect!
  begin
    counts = Mtaani::Seeds.load!
    Mtaani::Environ.log_info("Seeded #{Mtaani::Environ.instance.db_path}: #{counts.inspect}")
  ensure
    Mtaani::Database.disconnect!
  end
end
