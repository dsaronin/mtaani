#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../db/seeds"
require_relative "../app/location_dataset"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def build_query(lat:, lon:, granularity: :population, local_radius_km: 5.0, feature_radius_km: 5.0, max_features: 5, noise_filter: 2, include_pplx: false)
  Mtaani::LocationData.new_from_params(
    {
      lat: lat,
      lon: lon,
      precision: 5,
      granularity: granularity,
      local_radius_km: local_radius_km,
      feature_radius_km: feature_radius_km,
      max_features: max_features,
      noise_filter: noise_filter,
      include_pplx: include_pplx
    }
  )
end

tmp_dir = Dir.mktmpdir("mtaani_location_dataset_")
db_path = File.join(tmp_dir, "test_mtaani.sqlite3")

begin
  Mtaani::Database.connect!(db_path: db_path)
  Mtaani::Seeds.load!

  dataset = Mtaani::LocationDataset.new(db_path: db_path)

  # 1. Open ocean miss returns frozen LocationData with GeoData.empty
  ocean_query  = build_query(lat: 0.0, lon: -150.0, local_radius_km: 10.0, feature_radius_km: 10.0)
  ocean_result = dataset.locate_in_dataset(ocean_query)
  assert(ocean_result.is_a?(Mtaani::LocationData) && ocean_result.frozen?, "returns frozen LocationData on miss")
  assert(ocean_result.geo_data == Mtaani::GeoData.empty, "miss attaches GeoData.empty")
  assert(ocean_result.geo_data.empty?, "geo_data.empty? is true on miss")
  puts "PASS [LocationDataset empty miss]: returns GeoData.empty"

  # 2. Full match: verifies GeoPlace names, feature codes, and Haversine distances
  kyburz_query  = build_query(lat: 38.77408, lon: -120.29631, local_radius_km: 2.0, feature_radius_km: 20.0)
  kyburz_result = dataset.locate_in_dataset(kyburz_query)
  geo           = kyburz_result.geo_data

  assert(geo.matched?, "Kyburz query sets geo_data.matched? == true")
  assert(geo.local.size == 1, "local slot contains single GeoPlace")

  local_gp = geo.local.first
  assert(local_gp.is_a?(Mtaani::GeoPlace), "local entry is Mtaani::GeoPlace")
  assert(local_gp.name == "Kyburz", "Expected local name Kyburz, got #{local_gp.name}")
  assert(local_gp.code == "P.PPL", "Expected local code P.PPL, got #{local_gp.code}")
  assert(local_gp.distance == 0.0, "Expected 0.0 km distance at exact coordinates, got #{local_gp.distance}")

  assert(
    geo.features.map(&:name) == ["Eldorado National Forest", "Pyramid Peak", "South Fork American River"],
    "Expected priority-ranked feature names, got #{geo.features.map(&:name).inspect}"
  )
  geo.features.each do |feat|
    assert(feat.is_a?(Mtaani::GeoPlace), "feature entry is Mtaani::GeoPlace")
    assert(feat.code&.match?(/\A[A-Z]\.[A-Z0-9]+\z/), "feature #{feat.name} has composite GeoNames code (#{feat.code})")
    assert(feat.distance.is_a?(Float) && feat.distance >= 0.0, "feature #{feat.name} has non-negative distance (#{feat.distance})")
  end
  peak_gp = geo.features.find { |f| f.name == "Pyramid Peak" }
  assert(peak_gp.code == "T.PK" && peak_gp.distance > 10.0, "Pyramid Peak carries T.PK code and >10 km distance")

  assert(geo.nation == [Mtaani::GeoPlace.new(name: "United States", code: "US")], "hydrates nation slot")
  assert(geo.region == [Mtaani::GeoPlace.new(name: "California", code: "US.CA")], "hydrates region slot")
  assert(geo.admins == [Mtaani::GeoPlace.new(name: "El Dorado County", code: "US.CA.017")], "hydrates admins slot")
  puts "PASS [LocationDataset GeoPlace attributes]: verified names, codes, and distances for local and features"

  # 3. Feature-only anchor fallback (found_place.local is nil; anchor falls back to features.first)
  forest_query  = build_query(lat: 38.78000, lon: -120.30000, local_radius_km: 0.2, feature_radius_km: 5.0)
  forest_result = dataset.locate_in_dataset(forest_query)
  forest_geo    = forest_result.geo_data

  assert(forest_geo.matched?, "feature-only match reports matched? == true")
  assert(forest_geo.local == [], "local slot is empty when no settlement is within local_radius_km")
  assert(forest_geo.features.first&.name == "Eldorado National Forest", "features slot populated via feature anchor")
  assert(forest_geo.nation == [Mtaani::GeoPlace.new(name: "United States", code: "US")], "hydrates nation slot")
  assert(forest_geo.region == [Mtaani::GeoPlace.new(name: "California", code: "US.CA")], "hydrates region slot")
  assert(forest_geo.admins == [Mtaani::GeoPlace.new(name: "El Dorado County", code: "US.CA.017")], "hydrates admins slot")
  puts "PASS [LocationDataset feature-only fallback]: local=[], features populated cleanly"

  # 4. Settlement-only match (max_features: 0)
  oakland_query  = build_query(lat: 37.80437, lon: -122.27080, local_radius_km: 5.0, feature_radius_km: 5.0, max_features: 0)
  oakland_result = dataset.locate_in_dataset(oakland_query)
  oakland_geo    = oakland_result.geo_data

  assert(oakland_geo.matched?, "settlement-only match reports matched? == true")
  assert(oakland_geo.local.map(&:name) == ["Oakland"], "local slot contains Oakland")
  assert(oakland_geo.features == [], "features slot is empty when max_features=0")
  puts "PASS [LocationDataset settlement-only]: local=[Oakland], features=[]"
ensure
  Mtaani::Database.disconnect!
  FileUtils.rm_rf(tmp_dir)
end
