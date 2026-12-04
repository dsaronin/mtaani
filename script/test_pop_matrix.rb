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

  # ~35.62 km north (inside 50 km, outside 20 km): A.ADM3 pop 30,000
  insert_place(conn, id: 7, name: "Outer District", f_class: "A", f_code: "ADM3", domain: 5, pop: 30_000, lat: 38.1286, lon: target_lon)

  # ~55.66 km north (outside 50 km): P.PPL pop 2,000,000 (must be excluded)
  insert_place(conn, id: 8, name: "Distant Metropolis", f_class: "P", f_code: "PPL", domain: 4, pop: 2_000_000, lat: 38.3086, lon: target_lon)

  Mtaani::Database.disconnect!

  probe  = Mtaani::GeoProbe.new(db_path: db_path)
  matrix = probe.pop_matrix(lat: target_lat, lon: target_lon)

  assert(matrix.size == 5, "Expected 5 cumulative radius rows, got #{matrix.size}")
  assert(matrix.map { |r| r[:radius_km] } == [1.0, 5.0, 10.0, 20.0, 50.0], "Unexpected radius_km order: #{matrix.inspect}")

  # 1 km band: no populated fixtures within 1.0 km (closest is ~1.11 km)
  r1 = matrix[0]
  assert(r1[:rows_with_pop] == 0, "1km rows_with_pop expected 0, got #{r1[:rows_with_pop]}")
  assert(r1[:total_pop] == 0, "1km total_pop expected 0, got #{r1[:total_pop]}")
  assert(r1[:max_anchor] == "-", "1km max_anchor expected '-', got #{r1[:max_anchor]}")

  # 5 km band: Core City (400k P) + Core Ward (50k A)
  r5 = matrix[1]
  assert(r5[:rows_with_pop] == 2, "5km rows_with_pop expected 2, got #{r5[:rows_with_pop]}")
  assert(r5[:total_pop] == 450_000, "5km total_pop expected 450000, got #{r5[:total_pop]}")
  assert(r5[:p_pop] == 400_000, "5km p_pop expected 400000, got #{r5[:p_pop]}")
  assert(r5[:a_pop] == 50_000, "5km a_pop expected 50000, got #{r5[:a_pop]}")
  assert(r5[:max_pop] == 400_000, "5km max_pop expected 400000, got #{r5[:max_pop]}")
  assert(r5[:max_anchor].start_with?("Core City ("), "5km max_anchor unexpected: #{r5[:max_anchor]}")

  # 10 km band: + Inner Suburb (120k P)
  r10 = matrix[2]
  assert(r10[:rows_with_pop] == 3, "10km rows_with_pop expected 3, got #{r10[:rows_with_pop]}")
  assert(r10[:total_pop] == 570_000, "10km total_pop expected 570000, got #{r10[:total_pop]}")
  assert(r10[:p_pop] == 520_000, "10km p_pop expected 520000, got #{r10[:p_pop]}")
  assert(r10[:a_pop] == 50_000, "10km a_pop expected 50000, got #{r10[:a_pop]}")
  assert(r10[:max_pop] == 400_000, "10km max_pop expected 400000, got #{r10[:max_pop]}")

  # 20 km band: + Metro Neighbor (800k P, becomes new max_anchor)
  r20 = matrix[3]
  assert(r20[:rows_with_pop] == 4, "20km rows_with_pop expected 4, got #{r20[:rows_with_pop]}")
  assert(r20[:total_pop] == 1_370_000, "20km total_pop expected 1370000, got #{r20[:total_pop]}")
  assert(r20[:p_pop] == 1_320_000, "20km p_pop expected 1320000, got #{r20[:p_pop]}")
  assert(r20[:a_pop] == 50_000, "20km a_pop expected 50000, got #{r20[:a_pop]}")
  assert(r20[:max_pop] == 800_000, "20km max_pop expected 800000, got #{r20[:max_pop]}")
  assert(r20[:max_anchor].start_with?("Metro Neighbor ("), "20km max_anchor unexpected: #{r20[:max_anchor]}")

  # 50 km band: + Outer District (30k A), Distant Metropolis excluded
  r50 = matrix[4]
  assert(r50[:rows_with_pop] == 5, "50km rows_with_pop expected 5, got #{r50[:rows_with_pop]}")
  assert(r50[:total_pop] == 1_400_000, "50km total_pop expected 1400000, got #{r50[:total_pop]}")
  assert(r50[:p_pop] == 1_320_000, "50km p_pop expected 1320000, got #{r50[:p_pop]}")
  assert(r50[:a_pop] == 80_000, "50km a_pop expected 80000, got #{r50[:a_pop]}")
  assert(r50[:max_pop] == 800_000, "50km max_pop expected 800000, got #{r50[:max_pop]}")
  puts "PASS [GeoProbe#pop_matrix]: cumulative population matrix verified across 1, 5, 10, 20, and 50 km"

  # Wilderness query (no populated rows within 50 km)
  wild = probe.pop_matrix(lat: -45.0, lon: 170.0)
  assert(wild.all? { |r| r[:rows_with_pop] == 0 && r[:total_pop] == 0 && r[:max_anchor] == "-" }, "Expected zeroed wilderness matrix")
  puts "PASS [GeoProbe#pop_matrix]: empty wilderness region returns zeroed buckets"

  # Error validation
  assert_raises(Mtaani::MinorError, "Expected MinorError for invalid latitude") do
    probe.pop_matrix(lat: 95.0, lon: -122.0)
  end
  assert_raises(Mtaani::MajorError, "Expected MajorError for missing database") do
    Mtaani::GeoProbe.new(db_path: File.join(tmpdir, "missing.sqlite3")).pop_matrix(lat: target_lat, lon: target_lon)
  end
  puts "PASS [GeoProbe#pop_matrix]: coordinate and database error handling verified"
end
