#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../db/seeds"
require_relative "../app/models/place"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def build_target(lat:, lon:, local_radius_km: 5.0, feature_radius_km: 5.0, max_features: 5, noise_filter: 2, include_pplx: false)
  Mtaani::LocationData.new_from_params(
    {
      lat: lat,
      lon: lon,
      precision: 5,
      local_radius_km: local_radius_km,
      feature_radius_km: feature_radius_km,
      max_features: max_features,
      noise_filter: noise_filter,
      include_pplx: include_pplx
    }
  )
end

tmp_dir = Dir.mktmpdir("mtaani_place_locate_")
db_path = File.join(tmp_dir, "test_mtaani.sqlite3")

begin
  Mtaani::Database.connect!(db_path: db_path)
  Mtaani::Seeds.load!

  # 1. Open ocean miss returns FoundPlace.empty
  ocean_target = build_target(lat: 0.0, lon: -150.0, local_radius_km: 10.0, feature_radius_km: 10.0)
  ocean_result = Mtaani::Place.locate(ocean_target)
  assert(ocean_result == Mtaani::FoundPlace.empty, "open ocean returns FoundPlace.empty")
  assert(ocean_result.empty?, "empty result reports empty? == true")
  assert(!ocean_result.matched?, "empty result reports matched? == false")
  puts "PASS [Place.locate open ocean]: returns FoundPlace.empty"

  # 2. Bounding-box corner miss (inside square bounding box, outside Haversine radius)
  # Kyburz is at (38.77408, -120.29631). Offset ~1.8 km N and ~1.8 km E (~2.55 km diagonal):
  # inside a 2.0 km square box, outside a 2.0 km circular radius.
  corner_target = build_target(lat: 38.79030, lon: -120.27550, local_radius_km: 2.0, feature_radius_km: 2.0)
  assert(!Mtaani::Place.db_search(corner_target).empty?, "corner query yields R-Tree candidates")
  corner_result = Mtaani::Place.locate(corner_target)
  assert(corner_result == Mtaani::FoundPlace.empty, "corner candidates outside circular radius collapse to FoundPlace.empty")
  puts "PASS [Place.locate R-Tree corner miss]: returns FoundPlace.empty when candidates fall outside circular radius"

  # 3. Full match in Kyburz corridor (both local settlement and ranked features)
  kyburz_target = build_target(lat: 38.77408, lon: -120.29631, local_radius_km: 2.0, feature_radius_km: 20.0)
  kyburz_result = Mtaani::Place.locate(kyburz_target)
  assert(kyburz_result.matched?, "Kyburz query matches")
  assert(kyburz_result.local&.item_name == "Kyburz", "Expected local=Kyburz, got #{kyburz_result.local&.item_name}")
  assert(
    kyburz_result.features.map(&:item_name) == ["Eldorado National Forest", "Pyramid Peak", "South Fork American River"],
    "Expected priority-ranked features, got #{kyburz_result.features.map(&:item_name).inspect}"
  )
  puts "PASS [Place.locate Kyburz full match]: local=#{kyburz_result.local.item_name}, features=#{kyburz_result.features.size}"

  # 4. Partial match: feature-only (local is nil)
  forest_only_target = build_target(lat: 38.78000, lon: -120.30000, local_radius_km: 0.2, feature_radius_km: 5.0)
  forest_only_result = Mtaani::Place.locate(forest_only_target)
  assert(forest_only_result.matched?, "feature-only match reports matched? == true")
  assert(forest_only_result.local.nil?, "local is nil when no settlement lies within local_radius_km")
  assert(forest_only_result.features.first&.item_name == "Eldorado National Forest", "captures Eldorado National Forest")
  puts "PASS [Place.locate feature-only]: local=nil, features=[#{forest_only_result.features.map(&:item_name).join(', ')}]"

  # 5. Partial match: settlement-only (features is empty when max_features=0)
  city_only_target = build_target(lat: 37.80437, lon: -122.27080, local_radius_km: 5.0, feature_radius_km: 5.0, max_features: 0)
  city_only_result = Mtaani::Place.locate(city_only_target)
  assert(city_only_result.matched?, "settlement-only match reports matched? == true")
  assert(city_only_result.local&.item_name == "Oakland", "Expected local=Oakland, got #{city_only_result.local&.item_name}")
  assert(city_only_result.features.empty?, "features is empty when max_features=0")
  puts "PASS [Place.locate settlement-only]: local=Oakland, features=[]"

  # 6. Dar es Salaam cluster with include_pplx=true
  dar_target = build_target(lat: -6.76250, lon: 39.27780, local_radius_km: 10.0, feature_radius_km: 10.0, include_pplx: true)
  dar_result = Mtaani::Place.locate(dar_target)
  assert(dar_result.local&.item_name == "Msasani", "Expected local=Msasani with include_pplx=true, got #{dar_result.local&.item_name}")
  assert(dar_result.features.map(&:item_name) == ["Msasani Bay"], "Expected Msasani Bay feature")
  puts "PASS [Place.locate Dar es Salaam]: local=#{dar_result.local.item_name}, features=#{dar_result.features.map(&:item_name).join(', ')}"
ensure
  Mtaani::Database.disconnect!
  FileUtils.rm_rf(tmp_dir)
end
