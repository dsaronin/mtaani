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
    idx_places_country_codes
    idx_places_domain_feature
  ]
  missing_indexes = expected_indexes - indexes
  assert(missing_indexes.empty?, "Missing expected B-tree indexes: #{missing_indexes.join(', ')}")
  puts "PASS [Schema indexes]: all #{expected_indexes.size} B-tree indexes verified"

  # 4. Verify R*Tree spatial insert & bounding-box query
  conn.execute(<<~SQL)
    INSERT INTO places (geonameid, name, feature_class, feature_code, domain, subtype_weight, country_code, admin1_code, admin2_code, population, latitude, longitude)
    VALUES (160263, 'Dar es Salaam', 'P', 'PPLA', 4, 70, 'TZ', '23', '0702', 5383728, -6.82349, 39.26951);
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

  # 6. Database.with_connection lifecycle, reuse, and safeguards
  missing_db = "/tmp/mtaani_missing_#{Process.pid}.sqlite3"
  assert_raises(Mtaani::MajorError, "with_connection rejects missing database file") do
    Mtaani::Database.with_connection(db_path: missing_db) { |_c| nil }
  end
  assert(!File.exist?(missing_db), "with_connection does not create an empty file on missing path")

  # Cold call: connects, verifies schema, yields, and disconnects on exit
  yielded_name = Mtaani::Database.with_connection(db_path: test_db, verify_schema: true) do |scoped_conn|
    assert(Mtaani::Database.connected?, "with_connection connects when pool is closed")
    scoped_conn.select_value("SELECT name FROM places WHERE geonameid = 160263;")
  end
  assert(yielded_name == "Dar es Salaam", "with_connection yielded working connection")
  assert(!Mtaani::Database.connected?, "with_connection disconnects cold connection in ensure")

  # Warm call: reuses active pooled connection and preserves it on exit
  Mtaani::Database.connect!(db_path: test_db)
  Mtaani::Database.with_connection(db_path: test_db, verify_schema: true) do |reused_conn|
    cnt = reused_conn.select_value("SELECT COUNT(*) FROM places;").to_i
    assert(cnt == 1, "with_connection reused active pooled connection")
  end
  assert(Mtaani::Database.connected?, "with_connection preserves pre-existing pooled connection")

  # Schema verification failure on uninitialized SQLite file
  blank_db = "/tmp/mtaani_blank_#{Process.pid}.sqlite3"
  begin
    Mtaani::Database.connect!(db_path: blank_db)
    Mtaani::Database.disconnect!
    assert_raises(Mtaani::MajorError, "with_connection(verify_schema: true) rejects uninitialized DB") do
      Mtaani::Database.with_connection(db_path: blank_db, verify_schema: true) { |_c| nil }
    end
  ensure
    FileUtils.rm_f([blank_db, "#{blank_db}-wal", "#{blank_db}-shm"])
  end
  puts "PASS [Database.with_connection]: missing-file guard, cold disconnect, warm reuse, and schema check verified"
ensure
  Mtaani::Database.disconnect!
  FileUtils.rm_f([test_db, "#{test_db}-wal", "#{test_db}-shm"])
end
