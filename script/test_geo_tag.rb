#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../lib/mtaani/geo_tag"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

# 1. Low-level .new, immutability, structural equality, #to_h, #to_s
dar = Mtaani::GeoTag.new(lat: -6.7924, lon: 39.2083)
znz = Mtaani::GeoTag.new(lat: -6.1659, lon: 39.2026)

assert(dar.frozen?, "GeoTag instance is frozen")
assert(dar.lat == -6.7924 && dar.lon == 39.2083, "GeoTag stores lat and lon")
assert(dar == Mtaani::GeoTag.new(lat: -6.7924, lon: 39.2083), "GeoTag structural equality")
assert(dar.to_h == { lat: -6.7924, lon: 39.2083 }, "GeoTag#to_h")
assert(dar.to_s == "(-6.7924, 39.2083)", "GeoTag#to_s")
puts "PASS [GeoTag value semantics]: freeze, equality, #to_h, #to_s"

# 2. Boundary factory .new_from_raw coercion and validation
raw_tag = Mtaani::GeoTag.new_from_raw("-6.792354", "39.208328")
assert(raw_tag.frozen?, "GeoTag.new_from_raw returns frozen GeoTag")
assert(raw_tag.lat == -6.792354 && raw_tag.lon == 39.208328, "GeoTag.new_from_raw coerces string coordinates to Float")

[
  [nil, 39.2],
  [-6.79, ""],
  ["   ", 39.2],
  ["oakland", 39.2],
  [90.001, 0.0],
  [-90.001, 0.0],
  [0.0, 180.001],
  [0.0, -180.001],
  [Float::NAN, 39.2]
].each do |bad_lat, bad_lon|
  raised = false
  begin
    Mtaani::GeoTag.new_from_raw(bad_lat, bad_lon)
  rescue Mtaani::MinorError
    raised = true
  end
  assert(raised, "Expected Mtaani::MinorError for (#{bad_lat.inspect}, #{bad_lon.inspect})")
end
puts "PASS [GeoTag.new_from_raw]: coercion and boundary guardrails verified"

# 3. Quantization (#round) and spatial cell formatting (#cache_key)
quantized = raw_tag.round(4)
assert(quantized.frozen? && quantized.is_a?(Mtaani::GeoTag), "GeoTag#round returns frozen GeoTag")
assert(quantized == Mtaani::GeoTag.new(lat: -6.7924, lon: 39.2083), "GeoTag#round(4) quantizes coordinates")
assert(quantized.cache_key(4) == "-6.7924|39.2083", "GeoTag#cache_key(4) formats cell key")

istanbul = Mtaani::GeoTag.new_from_raw("41.0001", "28.9002").round(3)
assert(istanbul.cache_key(3) == "41.000|28.900", "GeoTag#cache_key preserves trailing zeros")
puts "PASS [GeoTag#round & #cache_key]: quantization and fixed-width cell formatting verified"

# 4. Bounding box computation (#bounding_box) and planetary clamping
kyburz = Mtaani::GeoTag.new(lat: 38.774, lon: -120.296)
box    = kyburz.bounding_box(15.0)
assert(box.frozen? && box.is_a?(Hash), "GeoTag#bounding_box returns frozen Hash")
assert(box.keys == %i[min_lat max_lat min_lon max_lon], "GeoTag#bounding_box keys")
assert(box[:min_lat] < kyburz.lat && box[:max_lat] > kyburz.lat, "Latitude bounds enclose center")
assert(box[:min_lon] < kyburz.lon && box[:max_lon] > kyburz.lon, "Longitude bounds enclose center")

# At mid-latitudes (~38.8 N), longitude delta in degrees exceeds latitude delta
lat_span = box[:max_lat] - box[:min_lat]
lon_span = box[:max_lon] - box[:min_lon]
assert(lon_span > lat_span, "Longitude degree span scales wider than latitude span away from equator")

# Polar and antimeridian clamping
north_pole_edge = Mtaani::GeoTag.new(lat: 89.95, lon: 179.95).bounding_box(50.0)
assert(north_pole_edge[:max_lat] == 90.0, "max_lat clamps to 90.0")
assert(north_pole_edge[:max_lon] == 180.0, "max_lon clamps to 180.0")

south_pole_edge = Mtaani::GeoTag.new(lat: -89.95, lon: -179.95).bounding_box(50.0)
assert(south_pole_edge[:min_lat] == -90.0, "min_lat clamps to -90.0")
assert(south_pole_edge[:min_lon] == -180.0, "min_lon clamps to -180.0")
puts "PASS [GeoTag#bounding_box]: degree spans and planetary clamping verified"

# 5. Haversine distance calculation (#distance_to)
assert(dar.distance_to(dar) == 0.0, "Zero distance to identical GeoTag")
dist = dar.distance_to(znz)
assert((dist - 69.66).abs < 0.1, "Expected Dar -> Zanzibar ~69.66 km, got #{dist}")
assert(dar.distance_to(znz) == znz.distance_to(dar), "Haversine distance is symmetric")
puts "PASS [GeoTag#distance_to]: symmetric great-circle distance (#{dist} km)"
