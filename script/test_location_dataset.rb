#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../db/schema"
require_relative "../app/location_dataset"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def insert_rtree(conn, id, lat, lon)
  conn.execute(
    "INSERT INTO places_rtree (id, min_lat, max_lat, min_lon, max_lon) VALUES (#{id}, #{lat}, #{lat}, #{lon}, #{lon});"
  )
end

Dir.mktmpdir("mtaani_dataset_test_") do |tmpdir|
  db_path = File.join(tmpdir, "test_geonames.sqlite3")
  FileUtils.touch(db_path)

  Mtaani::Database.with_connection(db_path: db_path, verify_schema: false) do |conn|
    Mtaani::Schema.create_all!(conn)

    conn.execute("INSERT INTO countries (code, name, geonameid) VALUES ('US', 'United States', 6252001);")
    conn.execute("INSERT INTO admin1_regions (code, country_code, admin1_code, name, geonameid) VALUES ('US.CA', 'US', 'CA', 'California', 5332921);")
    conn.execute("INSERT INTO admin2_divisions (code, country_code, admin1_code, admin2_code, name, geonameid) VALUES ('US.CA.001', 'US', 'CA', '001', 'Alameda County', 5322745);")

    # 1. Populated city anchor (Oakland) + nearby features with distinct subtype_weights
    conn.execute(<<~SQL)
      INSERT INTO places (geonameid, name, feature_class, feature_code, domain, subtype_weight, country_code, admin1_code, admin2_code, population, latitude, longitude)
      VALUES
        (1001, 'Oakland', 'P', 'PPLA2', 4, 60, 'US', 'CA', '001', 440000, 37.8044, -122.2712),
        (1002, 'Neighborhood Bench', 'S', 'OBPT', 2, 30, 'US', 'CA', NULL, 0, 37.8105, -122.2565),
        (1003, 'Lake Merritt', 'H', 'LK', 3, 55, 'US', 'CA', '001', 0, 37.8012, -122.2588),
        (1004, 'Oakland Museum', 'S', 'MUS', 2, 50, 'US', 'CA', '001', 0, 37.8075, -122.2580),
        (1005, 'Joaquin Miller Park', 'L', 'PRK', 3, 45, 'US', 'CA', '001', 0, 37.8130, -122.1850),
        (1006, 'Zero Weight Shed', 'S', 'BLDG', 0, 0, 'US', 'CA', '001', 0, 37.8104, -122.2564);
    SQL
    insert_rtree(conn, 1001, 37.8044, -122.2712)
    insert_rtree(conn, 1002, 37.8105, -122.2565)
    insert_rtree(conn, 1003, 37.8012, -122.2588)
    insert_rtree(conn, 1004, 37.8075, -122.2580)
    insert_rtree(conn, 1005, 37.8130, -122.1850)
    insert_rtree(conn, 1006, 37.8104, -122.2564)
  end

  dataset = Mtaani::LocationDataset.new(db_path: db_path)

  # 1. Urban coordinate resolves admin hierarchy (with admin2 fallback), gravity_arrow local, and subtype_weight-sorted features
  query  = Mtaani::LocationData.new_from_params({ lat: 37.8104, lon: -122.2564, precision: 4, max_features: 2 })
  result = dataset.locate_in_dataset(query)
  geo    = result.geo_data

  assert(result.is_a?(Mtaani::LocationData) && result.frozen?, "returns frozen LocationData")
  assert(geo.matched?, "resolved geo_data reports matched? == true")
  assert(geo.nation == [Mtaani::GeoPlace.new(name: "United States", code: "US")], "resolves nation")
  assert(geo.region == [Mtaani::GeoPlace.new(name: "California", code: "US.CA")], "resolves region")
  assert(geo.admins == [Mtaani::GeoPlace.new(name: "Alameda County", code: "US.CA.001")], "resolves admins via admin2 fallback")
  assert(geo.local.size == 1 && geo.local.first.name == "Oakland", "resolves local from gravity_arrow (#{geo.local.inspect})")
  assert(geo.local.first.distance.is_a?(Float) && geo.local.first.distance > 0.0, "attaches positive distance to local")

  assert(geo.features.size == 2, "caps features to max_features=2 (got #{geo.features.size})")
  assert(geo.features.map(&:name) == ["Neighborhood Bench", "Oakland Museum"], "filters subtype_weight > 0 and sorts nearest-to-farthest (#{geo.features.map(&:name).inspect})")
  assert(geo.features.first.code == "S.OBPT", "preserves feature item_code")
  puts "PASS [LocationDataset fixture]: admin fallback, gravity_arrow local, and distance-sorted weighted features verified"

  # 2. Respects max_features: 0
  zero_feat_query = Mtaani::LocationData.new_from_params({ lat: 37.8104, lon: -122.2564, max_features: 0 })
  zero_feat_res   = dataset.locate_in_dataset(zero_feat_query)
  assert(zero_feat_res.geo_data.features == [], "returns empty features when max_features == 0")
  assert(zero_feat_res.geo_data.local.first.name == "Oakland", "retains local when max_features == 0")
  puts "PASS [LocationDataset max_features=0]: suppresses features while retaining local"

# 3. Desolate open-ocean coordinate returns empty GeoData cleanly
  ocean_query = Mtaani::LocationData.new_from_params({ lat: 0.0, lon: -160.0 })
  ocean_res   = dataset.locate_in_dataset(ocean_query)
  assert(ocean_res.geo_data.empty?, "returns empty GeoData for desolate ocean coordinates")
  puts "PASS [LocationDataset desolate]: returns empty GeoData when no candidates or arrow exist"

  # 4. LocalResolver four-rule cascade & boundary checks
  anchor_tag     = Mtaani::GeoTag.new(lat: 37.8771, lon: -122.1797)
  dummy_tokens   = Mtaani::RadarLexTokens.new(z_tier: :z_city, j_horizon: :j_linear, x_profile: :x_sheet_core)
  local_arrow    = Mtaani::GravityArrow.new(
    name: "Orinda", anchor_geotag: anchor_tag, geotag_delta: { d_lat: 0.0, d_lon: 0.0 },
    distance_km: 0.2, bearing_deg: 0.0, population: 19_000, weight: 40
  )
  far_arrow      = Mtaani::GravityArrow.new(
    name: "Oakland", anchor_geotag: anchor_tag, geotag_delta: { d_lat: 0.0, d_lon: 0.0 },
    distance_km: 11.4, bearing_deg: 245.0, population: 433_000, weight: 75
  )
  near_arrow     = Mtaani::GravityArrow.new(
    name: "Lushoto", anchor_geotag: anchor_tag, geotag_delta: { d_lat: 0.0, d_lon: 0.0 },
    distance_km: 1.0, bearing_deg: 90.0, population: 28_000, weight: 55
  )
  sample_feature = Mtaani::GeoPlace.new(name: "Irente Viewpoint", code: "S.OBPT", distance: 0.1)

  # Rule 1: Skewed geometry + ![:remote, :desolate] + local_arrow + gravity_arrow > 5 km
  rule1_sol = Mtaani::RadarSolution.new(
    population_class: :village, geometry_class: :corridor, is_urban: true, feature_capture_radius: 5,
    gravity_arrow: far_arrow, local_gravity_arrow: local_arrow,
    radar_lex_tokens: dummy_tokens, transition_path: %i[start end]
  )
  rule1_local = dataset.send(:resolve_local, rule1_sol, [sample_feature])
  assert(rule1_local.size == 1 && rule1_local.first.name == "Orinda", "Rule 1 selects local_gravity_arrow over distant gravity_arrow and features")

  # Boundary: gravity_arrow <= 5.0 km skips Rule 1 and uses gravity_arrow (Rule 3)
  within_5km_sol = Mtaani::RadarSolution.new(
    population_class: :village, geometry_class: :fringe, is_urban: false, feature_capture_radius: 5,
    gravity_arrow: near_arrow, local_gravity_arrow: local_arrow,
    radar_lex_tokens: dummy_tokens, transition_path: %i[start end]
  )
  within_5km_local = dataset.send(:resolve_local, within_5km_sol, [sample_feature])
  assert(within_5km_local.first.name == "Lushoto", "Skips Rule 1 when gravity_arrow.distance_km <= 5.0 km")

  # Rule 2: :remote population excluded from Rule 1; non-urban terrain promotes features.first
  rule2_sol = Mtaani::RadarSolution.new(
    population_class: :remote, geometry_class: :wall, is_urban: false, feature_capture_radius: 20,
    gravity_arrow: far_arrow, local_gravity_arrow: local_arrow,
    radar_lex_tokens: dummy_tokens, transition_path: %i[start end]
  )
  rule2_local = dataset.send(:resolve_local, rule2_sol, [sample_feature])
  assert(rule2_local == [sample_feature], "Rule 2 promotes features.first for :remote :wall")

  # Boundary: :wilderness geometry excluded from Rule 1; promotes features.first via Rule 2
  wilderness_sol = Mtaani::RadarSolution.new(
    population_class: :rural, geometry_class: :wilderness, is_urban: false, feature_capture_radius: 20,
    gravity_arrow: far_arrow, local_gravity_arrow: local_arrow,
    radar_lex_tokens: dummy_tokens, transition_path: %i[start end]
  )
  assert(dataset.send(:resolve_local, wilderness_sol, [sample_feature]) == [sample_feature], "Excludes :wilderness from Rule 1")

  # Rule 3 & Rule 4: Default gravity_arrow and empty list fallback
  rule3_sol = Mtaani::RadarSolution.new(
    population_class: :metro, geometry_class: :core, is_urban: true, feature_capture_radius: 5,
    gravity_arrow: far_arrow, local_gravity_arrow: nil,
    radar_lex_tokens: dummy_tokens, transition_path: %i[start end]
  )
  assert(dataset.send(:resolve_local, rule3_sol, [sample_feature]).first.name == "Oakland", "Rule 3 defaults to gravity_arrow")

  rule4_sol = Mtaani::RadarSolution.new(
    population_class: :desolate, geometry_class: :desolate, is_urban: false, feature_capture_radius: 50,
    gravity_arrow: nil, local_gravity_arrow: nil,
    radar_lex_tokens: dummy_tokens, transition_path: %i[start end]
  )
  assert(dataset.send(:resolve_local, rule4_sol, []) == [], "Rule 4 returns empty array")
  puts "PASS [LocationDataset LocalResolver]: all 4 heuristic rules and boundary conditions verified"
end

# 5. Live database verification when data/geonames.sqlite3 exists
if Mtaani::Environ.instance.db_exists?
  live_dataset = Mtaani::LocationDataset.new
  oakland_res  = live_dataset.locate_in_dataset(Mtaani::LocationData.new_from_params({ lat: 37.8104, lon: -122.2564 }))
  assert(oakland_res.geo_data.matched?, "live DB resolves Oakland coordinate")
  assert(oakland_res.geo_data.local.first.name == "Oakland", "live DB resolves Oakland in local slot")

  orinda_res = live_dataset.locate_in_dataset(Mtaani::LocationData.new_from_params({ lat: 37.8771, lon: -122.1797 }))
  assert(orinda_res.geo_data.local.first.name == "Orinda", "live DB resolves Orinda via Rule 1 (got #{orinda_res.geo_data.local.inspect})")

  mombo_res = live_dataset.locate_in_dataset(Mtaani::LocationData.new_from_params({ lat: -4.8833, lon: 38.2833 }))
  assert(mombo_res.geo_data.local.first.name == "Mombo", "live DB resolves Mombo via Rule 1 (got #{mombo_res.geo_data.local.inspect})")

  puts "PASS [LocationDataset live DB]: resolved Oakland, Orinda, and Mombo accurately"
end
