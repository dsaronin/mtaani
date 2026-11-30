#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../app/importer"
require_relative "../app/models/place"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

Dir.mktmpdir("mtaani_promote_staging_test_") do |tmpdir|
  staging_dir = File.join(tmpdir, "staging")
  prod_dir    = File.join(tmpdir, "prod")
  target_db   = File.join(prod_dir, "geonames.sqlite3")
  FileUtils.mkdir_p([staging_dir, prod_dir])

  # 1. Seed legacy production DB and stale WAL/SHM sidecars
  File.write(target_db, "legacy production db bytes")
  File.write("#{target_db}-wal", "stale prod wal")
  File.write("#{target_db}-shm", "stale prod shm")

  # 2. Build and validate a complete staging DB from fixtures
  country_file = File.join(staging_dir, "countryInfo.txt")
  File.write(country_file, "TZ\tTZA\t834\tTZ\tTanzania\tDodoma\t945087\t56318348\tAF\t.tz\tTZS\tShilling\t255\t\t\tsw-TZ,en\t149590\t\t\n")

  admin1_file = File.join(staging_dir, "admin1CodesASCII.txt")
  File.write(admin1_file, "TZ.23\tDar es Salaam\tDar es Salaam\t160260\n")

  admin2_file = File.join(staging_dir, "admin2Codes.txt")
  File.write(admin2_file, "TZ.23.001\tKinondoni\tKinondoni\t157734\n")

  feature_file = File.join(staging_dir, "featureCodes_en.txt")
  File.write(feature_file, "P.PPLC\tcapital of a political entity\tcapital of a political entity\n")

  tz_file = File.join(staging_dir, "TZ.txt")
  File.write(tz_file, "160263\tDar es Salaam\tDar es Salaam\t\t-6.82349\t39.26951\tP\tPPLC\tTZ\t\t23\t001\t\t\t2698652\t\t24\tAfrica/Dar_es_Salaam\t2023-01-01\n")

  raw_files = {
    reference: {
      countries: country_file,
      admin1: admin1_file,
      admin2: admin2_file,
      feature_codes: feature_file
    },
    datasets: { "TZ" => tz_file }
  }

  importer = Mtaani::Importer.new(datasets: ["TZ"], staging_dir: staging_dir, target_db_path: target_db)
  importer.prepare_staging
  importer.load_datasets(raw_files)
  importer.build_indexes
  importer.validate_db

  # 3. Promote staging DB over target_db_path
  promoted = importer.promote_staging
  assert(promoted == target_db, "Expected promoted path #{target_db}, got #{promoted}")
  assert(!Mtaani::Database.connected?, "Expected active connection pool disconnected after promote_staging")
  assert(!File.exist?(importer.staging_db_path), "Expected staging DB moved out of staging_dir")
  assert(!File.exist?("#{target_db}-wal"), "Expected stale target -wal removed")
  assert(!File.exist?("#{target_db}-shm"), "Expected stale target -shm removed")
  puts "PASS [Importer#promote_staging]: atomically moved staging DB and cleared stale sidecars"

  # 4. Reconnect to promoted production DB and verify data + schema integrity
  conn = Mtaani::Database.connect!(db_path: target_db)
  Mtaani::Schema.verify!(conn)
  dar = Mtaani::Place.find(160263)
  assert(dar.name == "Dar es Salaam", "Expected Dar es Salaam in promoted DB")
  puts "PASS [Promoted DB]: Schema.verify! and ActiveRecord queries succeeded on promoted DB"

  # 5. Reject promotion when staging file is absent
  Mtaani::Database.disconnect!
  assert_raises(Mtaani::MajorError, "Expected MajorError when staging DB file is missing") do
    importer.promote_staging
  end
  puts "PASS [Importer#promote_staging]: raised MajorError when staging DB file was missing"
end
