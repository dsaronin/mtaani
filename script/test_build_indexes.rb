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

Dir.mktmpdir("mtaani_build_indexes_test_") do |tmpdir|
  staging_dir = File.join(tmpdir, "staging")
  target_db   = File.join(tmpdir, "prod", "geonames.sqlite3")
  FileUtils.mkdir_p(staging_dir)

  # 1. Seed TSV fixtures and load into staging DB
  country_file = File.join(staging_dir, "countryInfo.txt")
  File.write(country_file, "TZ\tTZA\t834\tTZ\tTanzania\tDodoma\t945087\t56318348\tAF\t.tz\tTZS\tShilling\t255\t\t\tsw-TZ,en\t149590\t\t\n")

  admin1_file = File.join(staging_dir, "admin1CodesASCII.txt")
  File.write(admin1_file, "TZ.23\tDar es Salaam\tDar es Salaam\t160260\n")

  admin2_file = File.join(staging_dir, "admin2Codes.txt")
  File.write(admin2_file, "TZ.23.001\tKinondoni\tKinondoni\t157734\n")

  feature_file = File.join(staging_dir, "featureCodes_en.txt")
  File.write(feature_file, "P.PPLC\tcapital of a political entity\tcapital of a political entity\nL.PRK\tpark\tpark\n")

  tz_file = File.join(staging_dir, "TZ.txt")
  File.write(tz_file, <<~TSV)
    160263\tDar es Salaam\tDar es Salaam\t\t-6.82349\t39.26951\tP\tPPLC\tTZ\t\t23\t001\t\t\t2698652\t\t24\tAfrica/Dar_es_Salaam\t2023-01-01
    999001\tCoco Beach Park\tCoco Beach Park\t\t-6.75200\t39.28600\tL\tPRK\tTZ\t\t23\t001\t\t\t0\t\t5\tAfrica/Dar_es_Salaam\t2023-01-01
  TSV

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

  # 2. Execute build_indexes
  assert(importer.build_indexes == true, "Expected build_indexes to return true")

  conn = Mtaani::Database.connection
  expected_indexes = %w[
    idx_admin1_country_code
    idx_admin1_country_geonameid
    idx_admin2_country_codes
    idx_admin2_country_geonameid
    idx_places_country_admin1
    idx_places_tier_feature
  ]
  actual_indexes = conn.select_values("SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_%';")
  missing_indexes = expected_indexes - actual_indexes
  assert(missing_indexes.empty?, "Missing secondary indexes: #{missing_indexes.join(', ')}")
  puts "PASS [Importer#build_indexes]: created all 6 secondary B-tree indexes"

  # 3. Verify places_rtree virtual table and 1:1 row parity with places
  place_count = conn.select_value("SELECT COUNT(*) FROM places;").to_i
  rtree_count = conn.select_value("SELECT COUNT(*) FROM places_rtree;").to_i
  assert(place_count == 2 && rtree_count == 2, "Expected 2 rows in places and places_rtree, got #{place_count}/#{rtree_count}")
  puts "PASS [Importer#build_indexes]: populated places_rtree with 1:1 row parity (#{rtree_count} rows)"

  # 4. Verify spatial R*Tree query through Place.locate
  target = Mtaani::LocationData.new_from_params({
    lat: -6.820,
    lon: 39.270,
    local_radius_km: 15.0,
    feature_radius_km: 15.0
  })
  found = Mtaani::Place.locate(target)
  assert(found.local&.item_name == "Dar es Salaam", "Expected local match Dar es Salaam, got #{found.local.inspect}")
  assert(found.features.first&.item_name == "Coco Beach Park", "Expected feature match Coco Beach Park")
  puts "PASS [Spatial Query]: Place.locate resolved local settlement and nearby feature via places_rtree"

  Mtaani::Database.disconnect!
end
