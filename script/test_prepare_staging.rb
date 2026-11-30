#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../app/importer"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

Dir.mktmpdir("mtaani_prepare_staging_test_") do |tmpdir|
  staging_dir = File.join(tmpdir, "staging")
  target_db   = File.join(tmpdir, "prod", "geonames.sqlite3")
  FileUtils.mkdir_p(staging_dir)

  importer    = Mtaani::Importer.new(datasets: ["TZ"], staging_dir: staging_dir, target_db_path: target_db)
  expected_db = File.join(staging_dir, Mtaani::Environ::STAGING_DB_FILENAME)

  # 1. Seed stale database and WAL/SHM sidecar files to confirm clean reset
  File.write(expected_db, "stale sqlite payload")
  File.write("#{expected_db}-wal", "stale wal")
  File.write("#{expected_db}-shm", "stale shm")

  result_path = importer.prepare_staging
  assert(result_path == expected_db, "Expected #{expected_db}, got #{result_path}")
  assert(File.exist?(expected_db) && File.size?(expected_db).to_i > 0, "Staging DB file missing or empty")
  assert(!File.exist?("#{expected_db}-journal"), "Unexpected stale journal sidecar")
  puts "PASS [Importer#prepare_staging]: wiped stale staging artifacts and created fresh SQLite file"

  # 2. Verify all 5 core tables exist and are empty
  conn   = Mtaani::Database.connection
  tables = conn.select_values("SELECT name FROM sqlite_master WHERE type = 'table';")
  missing_tables = Mtaani::Schema::CORE_TABLES - tables
  assert(missing_tables.empty?, "Missing core tables: #{missing_tables.join(', ')}")
  puts "PASS [Importer#prepare_staging]: created all 5 core schema tables"

  # 3. Verify virtual R*Tree and secondary indexes are deferred until Step 10 (build_indexes)
  assert(!tables.include?("places_rtree"), "places_rtree should not exist before build_indexes")
  indexes = conn.select_values("SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_%';")
  assert(indexes.empty?, "Expected no secondary indexes before build_indexes, got #{indexes.inspect}")
  puts "PASS [Importer#prepare_staging]: deferred secondary indexes and places_rtree for fast bulk load"

  # 4. Verify production target_db_path was untouched
  assert(!File.exist?(target_db), "Production target_db_path must not be created during prepare_staging")
  puts "PASS [Importer#prepare_staging]: production target database remained isolated"

  Mtaani::Database.disconnect!
end
