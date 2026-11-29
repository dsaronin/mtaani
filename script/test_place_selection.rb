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

tmp_dir = Dir.mktmpdir("mtaani_place_selection_")
db_path = File.join(tmp_dir, "test_mtaani.sqlite3")

begin
  Mtaani::Database.connect!(db_path: db_path)
  Mtaani::Seeds.load!

  # 1. Empty candidate input
  empty_target = build_target(lat: 38.77408, lon: -120.29631)
  assert(Mtaani::Place.choose_place_by_proximity([], empty_target).nil?, "returns nil on empty results")
  assert(Mtaani::Place.choose_features_by_proximity([], empty_target) == [], "returns [] on empty results")
  puts "PASS [empty results]: returns nil for place and [] for features"

  # 2. Kyburz corridor: asymmetric local_radius_km vs feature_radius_km
  # Kyburz is at (38.77408, -120.29631); Pyramid Peak is ~14.3 km away; Placerville is ~43.9 km away.
  kyburz_target = build_target(lat: 38.77408, lon: -120.29631, local_radius_km: 2.0, feature_radius_km: 20.0)
  candidates    = Mtaani::Place.db_search(kyburz_target)

  chosen_place = Mtaani::Place.choose_place_by_proximity(candidates, kyburz_target)
  assert(chosen_place.is_a?(Mtaani::PlaceData), "choose_place_by_proximity returns Mtaani::PlaceData")
  assert(chosen_place.item_name == "Kyburz", "Expected Kyburz as nearest populated place, got #{chosen_place&.item_name}")
  assert(chosen_place.item_code == "P.PPL", "Expected P.PPL item_code, got #{chosen_place&.item_code}")
  puts "PASS [choose_place_by_proximity Kyburz]: selected #{chosen_place.item_name} (#{chosen_place.item_code})"

  chosen_features = Mtaani::Place.choose_features_by_proximity(candidates, kyburz_target)
  feature_names   = chosen_features.map(&:item_name)
  assert(chosen_features.all? { |f| f.is_a?(Mtaani::PlaceData) }, "choose_features_by_proximity returns Array<PlaceData>")
  # Ranked by -priority_weight: Eldorado National Forest (100), Pyramid Peak (65), South Fork American River (40)
  assert(
    feature_names == ["Eldorado National Forest", "Pyramid Peak", "South Fork American River"],
    "Expected priority-ranked features, got #{feature_names.inspect}"
  )
  puts "PASS [choose_features_by_proximity priority ranking]: #{feature_names.join(' -> ')}"

  # 3. Tight local_radius_km excludes distant populated places while features still match
  remote_forest_target = build_target(lat: 38.78000, lon: -120.30000, local_radius_km: 0.2, feature_radius_km: 5.0)
  forest_candidates    = Mtaani::Place.db_search(remote_forest_target)
  assert(
    Mtaani::Place.choose_place_by_proximity(forest_candidates, remote_forest_target).nil?,
    "returns nil when nearest populated place exceeds local_radius_km"
  )
  forest_features = Mtaani::Place.choose_features_by_proximity(forest_candidates, remote_forest_target)
  assert(
    forest_features.first&.item_name == "Eldorado National Forest",
    "still returns features within feature_radius_km when no populated place is within local_radius_km"
  )
  puts "PASS [asymmetric radii]: nil place outside local_radius_km while features still match"

  # 4. max_features truncation and zero-cap behavior
  capped_target   = build_target(lat: 38.77408, lon: -120.29631, local_radius_km: 2.0, feature_radius_km: 20.0, max_features: 2)
  capped_features = Mtaani::Place.choose_features_by_proximity(candidates, capped_target)
  assert(
    capped_features.map(&:item_name) == ["Eldorado National Forest", "Pyramid Peak"],
    "max_features=2 slices top 2 ranked features, got #{capped_features.map(&:item_name).inspect}"
  )

  zero_target = build_target(lat: 38.77408, lon: -120.29631, local_radius_km: 2.0, feature_radius_km: 20.0, max_features: 0)
  assert(
    Mtaani::Place.choose_features_by_proximity(candidates, zero_target) == [],
    "max_features=0 returns empty Array"
  )
  puts "PASS [max_features cap]: enforces slicing and max_features=0"

  # 5. Oakland PPLX neighborhood vs city center proximity
  # Target at Adams Point (37.80910, -122.25640): Adams Point (~0 km) beats Oakland (~1.37 km) when include_pplx=true
  adams_with_pplx = build_target(lat: 37.80910, lon: -122.25640, local_radius_km: 5.0, feature_radius_km: 5.0, include_pplx: true)
  place_with_pplx = Mtaani::Place.choose_place_by_proximity(Mtaani::Place.db_search(adams_with_pplx), adams_with_pplx)
  assert(place_with_pplx&.item_name == "Adams Point", "include_pplx=true selects closer Adams Point over Oakland")

  adams_no_pplx = build_target(lat: 37.80910, lon: -122.25640, local_radius_km: 5.0, feature_radius_km: 5.0, include_pplx: false)
  place_no_pplx = Mtaani::Place.choose_place_by_proximity(Mtaani::Place.db_search(adams_no_pplx), adams_no_pplx)
  assert(place_no_pplx&.item_name == "Oakland", "include_pplx=false falls back to Oakland")
  puts "PASS [PPLX proximity selection]: Adams Point (include_pplx=true) vs Oakland (include_pplx=false)"
ensure
  Mtaani::Database.disconnect!
  FileUtils.rm_rf(tmp_dir)
end
