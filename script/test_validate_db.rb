#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../app/importer"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

Dir.mktmpdir("mtaani_validate_db_test_") do |tmpdir|
  staging_dir = File.join(tmpdir, "staging")
  target_db   = File.join(tmpdir, "prod", "geonames.sqlite3")
  FileUtils.mkdir_p(staging_dir)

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

  # 1. Reject database before build_indexes creates places_rtree
  assert_raises(Mtaani::MajorError, "Expected validate_db to fail when places_rtree is missing") do
    importer.validate_db
  end
  puts "PASS [Importer#validate_db]: rejected staging DB missing places_rtree"

  # 2. Pass once indexes and places_rtree are built
  importer.build_indexes
  assert(importer.validate_db == true, "Expected validate_db to return true on valid staging DB")
  puts "PASS [Importer#validate_db]: verified schema, integrity_check, and spatial parity"

  # 3. Reject when places_rtree row count diverges from places
  conn = Mtaani::Database.connection
  conn.execute("DELETE FROM places_rtree;")
  assert_raises(Mtaani::MajorError, "Expected validate_db to fail on places_rtree count mismatch") do
    importer.validate_db
  end
  puts "PASS [Importer#validate_db]: rejected places_rtree count mismatch"

  # 4. Reject when places table is empty
  conn.execute("DELETE FROM places;")
  assert_raises(Mtaani::MajorError, "Expected validate_db to fail when places table is empty") do
    importer.validate_db
  end
  puts "PASS [Importer#validate_db]: rejected empty places table"

  Mtaani::Database.disconnect!
end
