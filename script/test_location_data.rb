#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../lib/mtaani/location_data"
require_relative "fixtures/location_data_cases"

LocationData = Mtaani::LocationData

# 1. Verify valid fixture cases, #to_h, #cache_key, immutability, and #to_s output
LocationDataCases::VALID_CASES.each do |tc|
  loc = LocationData.new_from_params(tc[:params])

  raise "Expected frozen Data object for #{tc[:label]}" unless loc.frozen? && loc.is_a?(Data)

  tc[:expected].each do |attr, expected_val|
    actual_val = attr == :cache_key ? loc.cache_key : loc.public_send(attr)
    raise "[#{tc[:label]}] #{attr}: expected #{expected_val.inspect}, got #{actual_val.inspect}" unless actual_val == expected_val
  end

  h = loc.to_h
  raise "[#{tc[:label]}] #to_h missing :target_geotag" unless h[:target_geotag] == loc.target_geotag
  raise "[#{tc[:label]}] #to_h missing :raw_geotag" unless h[:raw_geotag] == loc.raw_geotag
  raise "[#{tc[:label]}] #to_h must not include :cache_key" if h.key?(:cache_key)

  rendered = loc.to_s
  raise "[#{tc[:label]}] #to_s missing header" unless rendered.include?("MTAANI Location Query")
  raise "[#{tc[:label]}] #to_s missing cache_key" unless rendered.include?(loc.cache_key)

  puts "PASS [valid]: #{tc[:label]}"
  puts rendered
end

# 2. Verify #match? across spatial cells and non-LocationData targets
LocationDataCases::MATCH_PAIRS.each do |pair|
  loc_a  = LocationData.new_from_params(pair[:a])
  loc_b  = LocationData.new_from_params(pair[:b])
  result = loc_a.match?(loc_b)

  raise "[#{pair[:label]}] expected match?=#{pair[:expected_match]}, got #{result}" unless result == pair[:expected_match]
  puts "PASS [match?]: #{pair[:label]} -> #{result}"
end

sample = LocationData.new_from_params({ lat: "38.7741", lon: "-120.2961" })
raise "Expected match?(String) to be false" if sample.match?(sample.cache_key)
raise "Expected match?(nil) to be false" if sample.match?(nil)
puts "PASS [match?]: non-LocationData targets safely return false"

# 3. Verify Data#with remains functional on public .new and GeoData composition
shifted = sample.with(target_geotag: Mtaani::GeoTag.new(lat: 39.0, lon: -121.0))
raise "Expected Data#with to recompute cache_key" unless shifted.cache_key == "39.000|-121.000"
puts "PASS [Data#with]: recomputes cache_key (#{shifted.cache_key})"

raise "Expected default geo_data to be GeoData.empty" unless sample.geo_data.equal?(Mtaani::GeoData.empty)

populated_geo = Mtaani::GeoData.new(
  nation: [Mtaani::GeoPlace.new(name: "United States", code: "US")],
  region: [Mtaani::GeoPlace.new(name: "California", code: "CA")],
  local:  [Mtaani::GeoPlace.new(name: "Kyburz", code: "P.PPL", distance: 0.4)]
)
resolved_loc = sample.with(geo_data: populated_geo)
raise "Expected resolved LocationData to be frozen" unless resolved_loc.frozen?
raise "Expected resolved geo_data to be matched" unless resolved_loc.geo_data.matched?
raise "Expected spatial identity to remain intact" unless resolved_loc.match?(sample)
raise "Expected #to_s to reflect matched geo_data" unless resolved_loc.to_s.include?("matched")
puts "PASS [GeoData]: composition, immutability, and spatial match preservation verified"

# 4. Verify invalid fixture cases raise Mtaani::MinorError
LocationDataCases::INVALID_CASES.each do |tc|
  begin
    LocationData.new_from_params(tc[:params])
    raise "[#{tc[:label]}] expected Mtaani::MinorError, but succeeded"
  rescue Mtaani::MinorError => e
    unless e.message.include?(tc[:error_match])
      raise "[#{tc[:label]}] expected error matching #{tc[:error_match].inspect}, got #{e.message.inspect}"
    end
    puts "PASS [invalid]: #{tc[:label]} -> #{e.message}"
  end
end

# 5. Verify target_geotag.distance_to Haversine calculation
origin  = LocationData.new_from_params({ lat: -6.7924, lon: 39.2083, precision: 4 })
znz_tag = Mtaani::GeoTag.new(lat: -6.1659, lon: 39.2026)
dist    = origin.target_geotag.distance_to(znz_tag)
raise "Expected distance ~69.66 km, got #{dist}" unless (dist - 69.66).abs < 0.1
puts "PASS [target_geotag.distance_to]: Dar->Zanzibar (#{dist} km) verified"
