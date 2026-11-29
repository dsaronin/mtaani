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

# 4. Haversine distance calculation (#distance_to)
assert(dar.distance_to(dar) == 0.0, "Zero distance to identical GeoTag")
dist = dar.distance_to(znz)
assert((dist - 69.66).abs < 0.1, "Expected Dar -> Zanzibar ~69.66 km, got #{dist}")
assert(dar.distance_to(znz) == znz.distance_to(dar), "Haversine distance is symmetric")
puts "PASS [GeoTag#distance_to]: symmetric great-circle distance (#{dist} km)"
