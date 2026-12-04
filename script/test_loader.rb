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
    S.BLDG\tbuilding\tbuilding
    null\tnot available\t
  TSV

  # 19-column GeoNames TSV rows:
  # 0:id 1:name 2:ascii 3:alt 4:lat 5:lon 6:class 7:code 8:cc 9:cc2 10:a1 11:a2 12:a3 13:a4 14:pop 15:elev 16:dem 17:tz 18:mod
  tz_file = File.join(staging_dir, "TZ.txt")
  File.write(tz_file, <<~TSV)
    160263\tDar es Salaam\tDar es Salaam\tDar,Mizizima\t-6.82349\t39.26951\tP\tPPLC\tTZ\t\t23\t001\t\t\t2698652\t\t24\tAfrica/Dar_es_Salaam\t2023-01-01
    1577882\tMikocheni\tMikocheni\t\t-6.76667\t39.25\tA\tADM3\tTZ\t\t23\t001\t1577882\t\t15000\t12\t-9999\tAfrica/Dar_es_Salaam\t2023-01-01
    999001\tIce House Reservoir\tIce House Reservoir\t\t38.8231\t-120.3612\tH\tRSV\tUS\t\tCA\t017\t\t\t0\t\t1661\tAmerica/Los_Angeles\t2023-01-01
    999002\tDeath Valley Basin\tDeath Valley Basin\t\t36.2419\t-116.8258\tL\tPRK\tUS\t\tCA\t027\t\t\t0\t\t-3\tAmerica/Los_Angeles\t2023-01-01
    999003\tSalton Sink Point\tSalton Sink Point\t\t33.3286\t-115.8434\tL\tPRK\tUS\t\tCA\t025\t\t\t0\t-9999\t-9999\tAmerica/Los_Angeles\t2023-01-01
    999010\tOakland City Hall\tOakland City Hall\t\t37.8053\t-122.2725\tS\tBLDG\tUS\t\tCA\t001\t\t\t0\t\t13\tAmerica/Los_Angeles\t2023-01-01
    999011\tUkumbi wa Jiji\tUkumbi wa Jiji\t\t-6.8165\t39.2894\tS\tBLDG\tTZ\t\t23\t001\t\t\t0\t\t10\tAfrica/Dar_es_Salaam\t2023-01-01
    999012\t新宿区役所\tShinjuku Kuyakusho\t\t35.6938\t139.7034\tS\tBLDG\tJP\t\t40\t\t\t\t0\t\t38\tAsia/Tokyo\t2023-01-01
    999013\tBeyoglu Belediyesi\tBeyoglu Belediyesi\t\t41.0322\t28.9775\tS\tBLDG\tTR\t\t34\t\t\t\t0\t\t65\tEurope/Istanbul\t2023-01-01
    999020\tEmpire State Building\tEmpire State Building\tESB,Empire State\t40.7484\t-73.9857\tS\tBLDG\tUS\t\tNY\t061\t\t\t0\t\t15\tAmerica/New_York\t2023-01-01
    999021\tNeighborhood Fire Station 4\tNeighborhood Fire Station 4\t\t37.8100\t-122.2600\tS\tBLDG\tUS\t\tCA\t001\t\t\t0\t\t20\tAmerica/Los_Angeles\t2023-01-01
    999030\tAlameda County\tAlameda County\tAlameda\t37.6017\t-121.7195\tA\tADM2\tUS\t\tCA\t001\t\t\t1671329\t\t150\tAmerica/Los_Angeles\t2023-01-01
    999031\tCalifornia\tCalifornia\tCA\t37.2502\t-119.7513\tA\tADM1\tUS\t\tCA\t\t\t\t39512223\t\t500\tAmerica/Los_Angeles\t2023-01-01
    999032\tIce House Dam\tIce House Dam\tIce House\t38.8240\t-120.3620\tS\tDAM\tUS\t\tCA\t017\t\t\t0\t\t1665\tAmerica/Los_Angeles\t2023-01-01
    999033\tLocal Elementary School\tLocal Elementary School\tLES\t37.8000\t-122.2500\tS\tSCH\tUS\t\tCA\t001\t\t\t0\t\t18\tAmerica/Los_Angeles\t2023-01-01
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
  assert(counts[:admitted_whitelist] == 5, "Expected 5 whitelist admissions, got #{counts[:admitted_whitelist]}")
  assert(counts[:admitted_special] == 4, "Expected 4 special-case S.BLDG admissions, got #{counts[:admitted_special]}")
  assert(counts[:admitted_popularity] == 1, "Expected 1 popularity S.BLDG admission, got #{counts[:admitted_popularity]}")
  assert(counts[:rejected_blacklist] == 4, "Expected 4 blacklist rejections, got #{counts[:rejected_blacklist]}")
  assert(counts[:rejected_unpopular] == 1, "Expected 1 unpopular S.BLDG rejection, got #{counts[:rejected_unpopular]}")
  assert(counts[:places] == 10, "Expected 10 total admitted places, got #{counts[:places]}")
  puts "PASS [Importer::Loader]: admission & rejection telemetry verified (#{counts.inspect})"

  # 3. Verify domain tier, popularity_count, and elevation sentinel normalization
  dar = Mtaani::Place.find(160263)
  assert(dar.domain == Mtaani::Environ::Weightings::DOMAIN_TIER_BY_KEY[:settlement], "Expected settlement domain for P.PPLC")
  assert(dar.popularity_count == 2, "Expected popularity_count=2 for Dar es Salaam, got #{dar.popularity_count}")
  assert(dar.elevation == 24, "Expected elevation=24, got #{dar.elevation.inspect}")

  mikocheni = Mtaani::Place.find(1577882)
  assert(mikocheni.domain == Mtaani::Environ::Weightings::DOMAIN_TIER_BY_KEY[:district], "Expected district domain for A.ADM3")
  assert(mikocheni.elevation == 12, "Expected dem=-9999 fallback to elevation=12, got #{mikocheni.elevation.inspect}")

  death_valley = Mtaani::Place.find(999002)
  assert(death_valley.elevation == -3, "Expected valid negative elevation=-3 preserved, got #{death_valley.elevation.inspect}")

  salton_sink = Mtaani::Place.find(999003)
  assert(salton_sink.elevation.nil?, "Expected -9999 sentinel normalized to nil, got #{salton_sink.elevation.inspect}")
  puts "PASS [Importer::Loader]: domain tiers, popularity_count, and elevation sentinel normalization verified"

  # 4. Verify special-case S.BLDG, popularity landmark S.BLDG, and blacklist exclusions
  [999001, 999010, 999011, 999012, 999013, 999020].each do |id|
    assert(Mtaani::Place.exists?(id), "Expected geonameid=#{id} to be admitted")
  end
  [999021, 999030, 999031, 999032, 999033].each do |id|
    assert(!Mtaani::Place.exists?(id), "Expected geonameid=#{id} to be rejected")
  end
  puts "PASS [Importer::Loader]: whitelist, special-case S.BLDG, popularity fallback, and blacklist gates verified"

  # 5. Verify ActiveRecord lookup models resolve staged reference rows
  place_data = dar.to_place_data
  assert(Mtaani::Country.locate(place_data).first&.name == "Tanzania", "Country lookup failed")
  assert(Mtaani::Admin1Region.locate(place_data).first&.name == "Dar es Salaam", "Admin1Region lookup failed")
  assert(Mtaani::Admin2Division.locate(place_data).first&.name == "Kinondoni", "Admin2Division lookup failed")
  puts "PASS [Models]: Country, Admin1Region, and Admin2Division resolved staged records"

  Mtaani::Database.disconnect!
end
