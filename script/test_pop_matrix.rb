#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../db/schema"
require_relative "../app/geo_probe"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

def insert_place(conn, id:, name:, f_class:, f_code:, domain:, pop:, lat:, lon:)
  conn.execute(<<~SQL)
    INSERT INTO places (geonameid, name, feature_class, feature_code, domain, country_code, population, popularity_count, latitude, longitude)
    VALUES (#{id}, #{conn.quote(name)}, #{conn.quote(f_class)}, #{conn.quote(f_code)}, #{domain}, 'US', #{pop}, 1, #{lat}, #{lon});
  SQL
  conn.execute(<<~SQL)
    INSERT INTO places_rtree (id, min_lat, max_lat, min_lon, max_lon)
    VALUES (#{id}, #{lat}, #{lat}, #{lon}, #{lon});
  SQL
end

Dir.mktmpdir("mtaani_pop_matrix_test_") do |tmpdir|
  db_path = File.join(tmpdir, "test_pop_matrix.sqlite3")
  conn    = Mtaani::Database.connect!(db_path: db_path)
  Mtaani::Schema.create_all!(conn)

  # Target anchor: 37.8086, -122.2564 (1 deg lat ~ 111.32 km => 0.01 deg ~ 1.113 km)
  target_lat = 37.8086
  target_lon = -122.2564
  target     = Mtaani::GeoTag.new_from_raw(target_lat, target_lon)

  # ~1.11 km north (inside 5 km): P.PPLA2 pop 400,000
  insert_place(conn, id: 1, name: "Core City", f_class: "P", f_code: "PPLA2", domain: 4, pop: 400_000, lat: 37.8186, lon: target_lon)

  # ~2.23 km north (inside 5 km): A.ADM3 pop 50,000
  insert_place(conn, id: 2, name: "Core Ward", f_class: "A", f_code: "ADM3", domain: 5, pop: 50_000, lat: 37.8286, lon: target_lon)

  # ~2.23 km south (inside 5 km): P.PPLX pop 0 (must be excluded)
  insert_place(conn, id: 3, name: "Zero Pop Neighborhood", f_class: "P", f_code: "PPLX", domain: 4, pop: 0, lat: 37.7886, lon: target_lon)

  # ~2.23 km east (inside 5 km): L.PRK pop 999 (non-A/P class, must be excluded)
  insert_place(conn, id: 4, name: "Park With Pop", f_class: "L", f_code: "PRK", domain: 3, pop: 999, lat: target_lat, lon: -122.2310)

  # ~7.79 km north (inside 10 km, outside 5 km): P.PPL pop 120,000
  insert_place(conn, id: 5, name: "Inner Suburb", f_class: "P", f_code: "PPL", domain: 4, pop: 120_000, lat: 37.8786, lon: target_lon)

  # ~15.58 km north (inside 20 km, outside 10 km): P.PPL pop 800,000 (new max_anchor)
  insert_place(conn, id: 6, name: "Metro Neighbor", f_class: "P", f_code: "PPL", domain: 4, pop: 800_000, lat: 37.9486, lon: target_lon)

  # ~55.66 km north (inside 60 km, outside 20 km): A.ADM3 pop 30,000
  insert_place(conn, id: 7, name: "Outer District", f_class: "A", f_code: "ADM3", domain: 5, pop: 30_000, lat: 38.3086, lon: target_lon)

  # ~66.79 km north (outside 60 km): P.PPL pop 2,000,000 (must be excluded)
  insert_place(conn, id: 8, name: "Distant Metropolis", f_class: "P", f_code: "PPL", domain: 4, pop: 2_000_000, lat: 38.4086, lon: target_lon)

  # ~2.23 km south (inside 5 km): S.BLDG pop 0 (structure proxy for spot_counts_within)
  insert_place(conn, id: 9, name: "Civic Landmark", f_class: "S", f_code: "BLDG", domain: 3, pop: 0, lat: 37.7886, lon: target_lon)

  Mtaani::Database.disconnect!

  probe  = Mtaani::GeoProbe.new(db_path: db_path)
  matrix = probe.pop_matrix(target)

  assert(matrix.size == 4, "Expected 4 cumulative radius rows, got #{matrix.size}")
  assert(matrix.map { |r| r[:radius_km] } == [5.0, 10.0, 20.0, 60.0], "Unexpected radius_km order: #{matrix.inspect}")

  # 5 km band: Core City (400k P) + Core Ward (50k A)
  r5 = matrix[0]
  assert(r5[:rows_with_pop] == 2, "5km rows_with_pop expected 2, got #{r5[:rows_with_pop]}")
  assert(r5[:total_pop] == 450_000, "5km total_pop expected 450000, got #{r5[:total_pop]}")
  assert(r5[:p_pop] == 400_000, "5km p_pop expected 400000, got #{r5[:p_pop]}")
  assert(r5[:a_pop] == 50_000, "5km a_pop expected 50000, got #{r5[:a_pop]}")
  assert(r5[:max_pop] == 400_000, "5km max_pop expected 400000, got #{r5[:max_pop]}")
  assert(r5[:max_anchor].start_with?("Core City ("), "5km max_anchor unexpected: #{r5[:max_anchor]}")

  # 10 km band: + Inner Suburb (120k P)
  r10 = matrix[1]
  assert(r10[:rows_with_pop] == 3, "10km rows_with_pop expected 3, got #{r10[:rows_with_pop]}")
  assert(r10[:total_pop] == 570_000, "10km total_pop expected 570000, got #{r10[:total_pop]}")
  assert(r10[:p_pop] == 520_000, "10km p_pop expected 520000, got #{r10[:p_pop]}")
  assert(r10[:a_pop] == 50_000, "10km a_pop expected 50000, got #{r10[:a_pop]}")
  assert(r10[:max_pop] == 400_000, "10km max_pop expected 400000, got #{r10[:max_pop]}")

  # 20 km band: + Metro Neighbor (800k P, becomes new max_anchor)
  r20 = matrix[2]
  assert(r20[:rows_with_pop] == 4, "20km rows_with_pop expected 4, got #{r20[:rows_with_pop]}")
  assert(r20[:total_pop] == 1_370_000, "20km total_pop expected 1370000, got #{r20[:total_pop]}")
  assert(r20[:p_pop] == 1_320_000, "20km p_pop expected 1320000, got #{r20[:p_pop]}")
  assert(r20[:a_pop] == 50_000, "20km a_pop expected 50000, got #{r20[:a_pop]}")
  assert(r20[:max_pop] == 800_000, "20km max_pop expected 800000, got #{r20[:max_pop]}")
  assert(r20[:max_anchor].start_with?("Metro Neighbor ("), "20km max_anchor unexpected: #{r20[:max_anchor]}")

  # 60 km band: + Outer District (30k A), Distant Metropolis excluded
  r60 = matrix[3]
  assert(r60[:rows_with_pop] == 5, "60km rows_with_pop expected 5, got #{r60[:rows_with_pop]}")
  assert(r60[:total_pop] == 1_400_000, "60km total_pop expected 1400000, got #{r60[:total_pop]}")
  assert(r60[:p_pop] == 1_320_000, "60km p_pop expected 1320000, got #{r60[:p_pop]}")
  assert(r60[:a_pop] == 80_000, "60km a_pop expected 80000, got #{r60[:a_pop]}")
  assert(r60[:max_pop] == 800_000, "60km max_pop expected 800000, got #{r60[:max_pop]}")
  puts "PASS [GeoProbe#pop_matrix]: cumulative population matrix verified across 5, 10, 20, and 60 km"

  # Probe verification with GeoTag
  probed = probe.probe(target, radius_km: 5.0)
  assert(probed.size == 5, "Expected 5 places within 5 km, got #{probed.size}")
  assert(probed.first[:name] == "Core City", "Expected nearest place Core City, got #{probed.first[:name]}")
  puts "PASS [GeoProbe#probe]: GeoTag proximity query verified"

  # GeoProbe#pop_spatial verification (returns Array<Mtaani::GeoPop> with name, geotag, population)
  geo_pops = probe.pop_spatial(target)
  assert(geo_pops.is_a?(Array) && geo_pops.size == 5, "Expected 5 GeoPop records within 60 km, got #{geo_pops.size}")
  assert(
    geo_pops.all? { |gp| gp.is_a?(Mtaani::GeoPop) && gp.name.is_a?(String) && !gp.name.empty? && gp.geotag.is_a?(Mtaani::GeoTag) && gp.population.is_a?(Integer) },
    "Expected immutable Mtaani::GeoPop value objects with name"
  )
  assert(geo_pops.sum(&:population) == 1_400_000, "Expected total GeoPop population 1,400,000, got #{geo_pops.sum(&:population)}")
  wild_target = Mtaani::GeoTag.new_from_raw(-45.0, 170.0)
  assert(probe.pop_spatial(wild_target).empty?, "Expected [] for empty wilderness region")
  puts "PASS [GeoProbe#pop_spatial]: P.PPL* and A.ADM3 GeoPop extraction with names verified"

  # GeoProbe#spot_counts_within verification (counts feature_class = 'S' within 5 km)
  spot_counts = probe.spot_counts_within([target, wild_target])
  assert(spot_counts[target] == 1, "Expected 1 S.* record within 5 km of target, got #{spot_counts[target]}")
  assert(spot_counts[wild_target] == 0, "Expected 0 S.* records near wilderness target, got #{spot_counts[wild_target]}")
  assert(probe.spot_counts_within([]).empty?, "Expected {} for empty geotag list")
  puts "PASS [GeoProbe#spot_counts_within]: 5 km S.* structure pinhole counts verified"

  # Wilderness query (no populated rows within 60 km)
  wild = probe.pop_matrix(wild_target)
  assert(wild.all? { |r| r[:rows_with_pop] == 0 && r[:total_pop] == 0 && r[:max_anchor] == "-" }, "Expected zeroed wilderness matrix")
  puts "PASS [GeoProbe#pop_matrix]: empty wilderness region returns zeroed buckets"

  # Error validation
  assert_raises(Mtaani::MinorError, "Expected MinorError for invalid latitude") do
    Mtaani::GeoTag.new_from_raw(95.0, -122.0)
  end
  assert_raises(Mtaani::MinorError, "Expected MinorError for non-GeoTag in pop_matrix") do
    probe.pop_matrix("37.8086,-122.2564")
  end
  assert_raises(Mtaani::MinorError, "Expected MinorError for non-GeoTag in pop_spatial") do
    probe.pop_spatial([target_lat, target_lon])
  end
  assert_raises(Mtaani::MinorError, "Expected MinorError for invalid geotag list in spot_counts_within") do
    probe.spot_counts_within("invalid")
  end
  assert_raises(Mtaani::MinorError, "Expected MinorError for non-GeoTag in probe") do
    probe.probe([target_lat, target_lon])
  end
  assert_raises(Mtaani::MajorError, "Expected MajorError for missing database") do
    Mtaani::GeoProbe.new(db_path: File.join(tmpdir, "missing.sqlite3")).pop_matrix(target)
  end
  puts "PASS [GeoProbe]: GeoTag type checks, coordinate bounds, and database error handling verified"
end
