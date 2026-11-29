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

def build_target(lat:, lon:, local_radius_km: 5.0, feature_radius_km: 5.0, noise_filter: 2, include_pplx: false)
  Mtaani::LocationData.new_from_params(
    {
      lat: lat,
      lon: lon,
      precision: 5,
      local_radius_km: local_radius_km,
      feature_radius_km: feature_radius_km,
      noise_filter: noise_filter,
      include_pplx: include_pplx
    }
  )
end

tmp_dir = Dir.mktmpdir("mtaani_db_search_")
db_path = File.join(tmp_dir, "test_mtaani.sqlite3")

begin
  Mtaani::Database.connect!(db_path: db_path)
  Mtaani::Seeds.load!

  # 1. Empty result contract in open ocean
  ocean_target  = build_target(lat: 0.0, lon: -150.0, local_radius_km: 10.0, feature_radius_km: 10.0)
  ocean_results = Mtaani::Place.db_search(ocean_target)
  assert(ocean_results.is_a?(Array), "db_search returns an Array on empty match")
  assert(ocean_results.empty?, "db_search returns [] when no records fall inside bounds")
  puts "PASS [Place.db_search empty match]: returns empty Array"

  # 2. Kyburz corridor: R-Tree spatial bounds and noise_tier filtering
  kyburz_tight = build_target(lat: 38.77408, lon: -120.29631, local_radius_km: 2.0, feature_radius_km: 2.0, noise_filter: 2)
  tight_hits   = Mtaani::Place.db_search(kyburz_tight)
  tight_names  = tight_hits.map(&:name).sort

  assert(tight_hits.all? { |r| r.is_a?(Mtaani::Place) }, "db_search elements are Mtaani::Place instances")
  assert(
    tight_names == ["Eldorado National Forest", "Kyburz", "South Fork American River"],
    "Expected tight Kyburz candidates at noise_filter=2, got #{tight_names.inspect}"
  )
  puts "PASS [Place.db_search Kyburz tight & noise_filter=2]: #{tight_names.join(', ')}"

  # Lower noise_filter to 1 (all) to include US Highway 50 (noise_tier=1)
  kyburz_all_noise = build_target(lat: 38.77408, lon: -120.29631, local_radius_km: 2.0, feature_radius_km: 2.0, noise_filter: 1)
  all_noise_names  = Mtaani::Place.db_search(kyburz_all_noise).map(&:name).sort
  assert(all_noise_names.include?("US Highway 50"), "noise_filter=1 includes tier-1 road feature")
  puts "PASS [Place.db_search noise_filter=1]: includes US Highway 50"

  # Expand feature_radius_km to 20 km to capture Pyramid Peak while excluding Placerville (~44 km)
  kyburz_wide = build_target(lat: 38.77408, lon: -120.29631, local_radius_km: 5.0, feature_radius_km: 20.0, noise_filter: 2)
  wide_names  = Mtaani::Place.db_search(kyburz_wide).map(&:name).sort
  assert(wide_names.include?("Pyramid Peak"), "20 km feature_radius_km captures Pyramid Peak")
  assert(!wide_names.include?("Placerville"), "20 km radius excludes Placerville (~44 km away)")
  puts "PASS [Place.db_search max search radius]: captures Pyramid Peak, excludes distant Placerville"

  # 3. Oakland / Lake Merritt: include_pplx flag filtering
  oakland_no_pplx   = build_target(lat: 37.80437, lon: -122.27080, local_radius_km: 5.0, feature_radius_km: 5.0, include_pplx: false)
  no_pplx_names     = Mtaani::Place.db_search(oakland_no_pplx).map(&:name).sort
  assert(!no_pplx_names.include?("Adams Point"), "include_pplx=false excludes P.PPLX Adams Point")
  assert(
    no_pplx_names == ["Lake Merritt", "Lakeside Park", "Oakland"],
    "Expected Oakland cluster without PPLX, got #{no_pplx_names.inspect}"
  )

  oakland_with_pplx = build_target(lat: 37.80437, lon: -122.27080, local_radius_km: 5.0, feature_radius_km: 5.0, include_pplx: true)
  with_pplx_names   = Mtaani::Place.db_search(oakland_with_pplx).map(&:name).sort
  assert(with_pplx_names.include?("Adams Point"), "include_pplx=true includes P.PPLX Adams Point")
  puts "PASS [Place.db_search include_pplx]: toggles P.PPLX candidate inclusion"

  # 4. Dar es Salaam cluster: southern/eastern hemisphere coordinates
  dar_target = build_target(lat: -6.82349, lon: 39.26951, local_radius_km: 10.0, feature_radius_km: 10.0, include_pplx: true)
  dar_names  = Mtaani::Place.db_search(dar_target).map(&:name).sort
  assert(
    dar_names == ["Dar es Salaam", "Msasani", "Msasani Bay"],
    "Expected Dar es Salaam cluster records, got #{dar_names.inspect}"
  )
  puts "PASS [Place.db_search Dar es Salaam]: #{dar_names.join(', ')}"
ensure
  Mtaani::Database.disconnect!
  FileUtils.rm_rf(tmp_dir)
end
