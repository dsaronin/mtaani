#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../app/importer"
require_relative "../app/models/country"
require_relative "../app/models/admin1_region"
require_relative "../app/models/admin2_division"
require_relative "../app/models/place"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

Dir.mktmpdir("mtaani_loader_test_") do |tmpdir|
  staging_dir = File.join(tmpdir, "staging")
  target_db   = File.join(tmpdir, "prod", "geonames.sqlite3")
  FileUtils.mkdir_p(staging_dir)

  # 1. Write realistic GeoNames TSV fixtures
  country_file = File.join(staging_dir, "countryInfo.txt")
  File.write(country_file, <<~TSV)
    #ISO\tISO3\tISO-Numeric\tfips\tCountry\tCapital\tArea\tPopulation\tContinent\ttld\tCurrencyCode\tCurrencyName\tPhone\tPostal\tPostalRegex\tLanguages\tgeonameid\tneighbours\tEquivalentFipsCode
    TZ\tTZA\t834\tTZ\tTanzania\tDodoma\t945087\t56318348\tAF\t.tz\tTZS\tShilling\t255\t\t\tsw-TZ,en\t149590\tMZ,KE,CD,RW,BI,ZM,MW,UG\t
    US\tUSA\t840\tUS\tUnited States\tWashington\t9629091\t327167434\tNA\t.us\tUSD\tDollar\t1\t#####\t^\\d{5}\$\ten-US\t6252001\tCA,MX,CU\t
  TSV

  admin1_file = File.join(staging_dir, "admin1CodesASCII.txt")
  File.write(admin1_file, <<~TSV)
    TZ.23\tDar es Salaam\tDar es Salaam\t160260
    US.CA\tCalifornia\tCalifornia\t5332921
  TSV

  admin2_file = File.join(staging_dir, "admin2Codes.txt")
  File.write(admin2_file, <<~TSV)
    TZ.23.001\tKinondoni\tKinondoni\t157734
    US.CA.001\tAlameda County\tAlameda County\t5322745
  TSV

  feature_file = File.join(staging_dir, "featureCodes_en.txt")
  File.write(feature_file, <<~TSV)
    P.PPLC\tcapital of a political entity\tcapital of a political entity
    L.PRK\tpark\tpark, area
    S.FRM\tfarm\tfarm
    null\tnot available\t
  TSV

  tz_file = File.join(staging_dir, "TZ.txt")
  File.write(tz_file, <<~TSV)
    160263\tDar es Salaam\tDar es Salaam\t\t-6.82349\t39.26951\tP\tPPLC\tTZ\t\t23\t001\t\t\t2698652\t\t24\tAfrica/Dar_es_Salaam\t2023-01-01
    1577882\tMikocheni\tMikocheni\t\t-6.76667\t39.25\tP\tPPLX\tTZ\t\t23\t001\t\t\t15000\t\t18\tAfrica/Dar_es_Salaam\t2023-01-01
    999001\tSerengeti National Park\tSerengeti National Park\t\t-2.33333\t34.83333\tL\tPRK\tTZ\t\t23\t\t\t\t0\t\t1500\tAfrica/Dar_es_Salaam\t2023-01-01
    999002\tSmall Farmstead\tSmall Farmstead\t\t-6.80\t39.25\tS\tFRM\tTZ\t\t23\t\t\t\t0\t\t20\tAfrica/Dar_es_Salaam\t2023-01-01
    999003\tForeign Border Town\tForeign Border Town\t\t-1.28\t36.82\tP\tPPL\tKE\t\t05\t\t\t\t50000\t\t1600\tAfrica/Nairobi\t2023-01-01
  TSV

  raw_files = {
    reference: {
      countries: country_file,
      admin1: admin1_file,
      admin2: admin2_file,
      feature_codes: feature_file
    },
    datasets: {
      "TZ" => tz_file
    }
  }

  # 2. Prepare staging DB and execute load_datasets
  importer = Mtaani::Importer.new(datasets: ["TZ"], staging_dir: staging_dir, target_db_path: target_db)
  importer.prepare_staging
  counts = importer.load_datasets(raw_files)

  assert(counts[:countries] == 2, "Expected 2 countries, got #{counts[:countries]}")
  assert(counts[:admin1_regions] == 2, "Expected 2 admin1_regions, got #{counts[:admin1_regions]}")
  assert(counts[:admin2_divisions] == 2, "Expected 2 admin2_divisions, got #{counts[:admin2_divisions]}")
  assert(counts[:feature_codes] == 3, "Expected 3 valid feature_codes (skipping 'null'), got #{counts[:feature_codes]}")
  assert(counts[:places] == 4, "Expected 4 TZ places (filtering out KE row), got #{counts[:places]}")
  puts "PASS [Importer::Loader]: loaded reference tables and filtered dataset places (#{counts.inspect})"

  # 3. Verify noise_tier and priority_weight classification on persisted rows
  dar = Mtaani::Place.find(160263)
  assert(dar.noise_tier == Mtaani::Environ::NOISE_TIER_BY_KEY[:major], "Expected major tier for PPLC Dar es Salaam")
  assert(dar.priority_weight == 60, "Expected populated weight 60 for Dar es Salaam, got #{dar.priority_weight}")

  park = Mtaani::Place.find(999001)
  assert(park.noise_tier == Mtaani::Environ::NOISE_TIER_BY_KEY[:major], "Expected major tier for L.PRK")
  assert(park.priority_weight == 100, "Expected weight 100 for L.PRK, got #{park.priority_weight}")

  farm = Mtaani::Place.find(999002)
  assert(farm.noise_tier == Mtaani::Environ::NOISE_TIER_BY_KEY[:none], "Expected none tier (0) for S.FRM noise")
  puts "PASS [Importer::Loader]: verified noise_tier and priority_weight classification"

  # 4. Verify ActiveRecord lookup models resolve staged reference rows
  place_data = dar.to_place_data
  assert(Mtaani::Country.locate(place_data).first&.name == "Tanzania", "Country lookup failed")
  assert(Mtaani::Admin1Region.locate(place_data).first&.name == "Dar es Salaam", "Admin1Region lookup failed")
  assert(Mtaani::Admin2Division.locate(place_data).first&.name == "Kinondoni", "Admin2Division lookup failed")
  puts "PASS [Models]: Country, Admin1Region, and Admin2Division resolved staged records"

  Mtaani::Database.disconnect!
end
