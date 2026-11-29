#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require_relative "../config/boot"
require_relative "../lib/mtaani/database"
require_relative "../db/schema"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

test_db = "/tmp/mtaani_test_schema_#{Process.pid}.sqlite3"

begin
  FileUtils.rm_f([test_db, "#{test_db}-wal", "#{test_db}-shm"])

  # 1. Connection & PRAGMA configuration
  assert_raises(Mtaani::MajorError, "Database.connect! rejects blank path") do
    Mtaani::Database.connect!(db_path: "  ")
  end

  conn = Mtaani::Database.connect!(db_path: test_db)
  assert(Mtaani::Database.connected?, "Database reports connected? == true")
  assert(File.exist?(test_db), "SQLite database file created at #{test_db}")

  journal_mode = conn.select_value("PRAGMA journal_mode;")
  assert(journal_mode.downcase == "wal", "Expected WAL journal_mode, got #{journal_mode}")
  puts "PASS [Database.connect!]: connected with WAL mode enabled"

  # 2. Schema creation & idempotency
  assert(Mtaani::Schema.create_all!(conn) == true, "Schema.create_all! returns true")
  assert(Mtaani::Schema.create_all!(conn) == true, "Schema.create_all! is idempotent")
  assert(Mtaani::Schema.verify!(conn) == true, "Schema.verify! passes all tables and integrity_check")
  puts "PASS [Schema.create_all!]: all 5 tables, B-tree indexes, and places_rtree verified"

  # 3. Verify expected B-tree indexes
  indexes = conn.select_values("SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_%';")
  expected_indexes = %w[
    idx_admin1_country_code
    idx_admin1_country_geonameid
    idx_admin2_country_codes
    idx_admin2_country_geonameid
    idx_places_country_admin1
    idx_places_tier_feature
  ]
  missing_indexes = expected_indexes - indexes
  assert(missing_indexes.empty?, "Missing expected B-tree indexes: #{missing_indexes.join(', ')}")
  puts "PASS [Schema indexes]: all #{expected_indexes.size} B-tree indexes verified"

  # 4. Verify R*Tree spatial insert & bounding-box query
  conn.execute(<<~SQL)
    INSERT INTO places (geonameid, name, feature_class, feature_code, noise_tier, priority_weight, country_code, admin1_code, admin2_code, population, latitude, longitude)
    VALUES (160263, 'Dar es Salaam', 'P', 'PPLA', 2, 100, 'TZ', '23', '0702', 5383728, -6.82349, 39.26951);
  SQL
  conn.execute("INSERT INTO places_rtree (id, min_lat, max_lat, min_lon, max_lon) VALUES (160263, -6.82349, -6.82349, 39.26951, 39.26951);")

  rtree_hits = conn.select_values(<<~SQL)
    SELECT p.name
    FROM places p
    INNER JOIN places_rtree r ON r.id = p.geonameid
    WHERE r.max_lat >= -6.90 AND r.min_lat <= -6.75
      AND r.max_lon >= 39.20 AND r.min_lon <= 39.35;
  SQL
  assert(rtree_hits == ["Dar es Salaam"], "R*Tree spatial join returned #{rtree_hits.inspect}")
  puts "PASS [places_rtree]: R*Tree bounding-box join returned Dar es Salaam"

  # 5. Clean disconnect
  Mtaani::Database.disconnect!
  assert(!Mtaani::Database.connected?, "Database reports connected? == false after disconnect!")
  puts "PASS [Database.disconnect!]: connection pool cleanly disconnected"
ensure
  Mtaani::Database.disconnect!
  FileUtils.rm_f([test_db, "#{test_db}-wal", "#{test_db}-shm"])
end
