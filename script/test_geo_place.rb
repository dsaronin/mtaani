#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require_relative "../config/boot"
require_relative "../lib/mtaani/geo_place"

GeoPlace = Mtaani::GeoPlace

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

# 1. Construction, immutability, and distance rounding
country = GeoPlace.new(name: "Tanzania", code: "TZ")
assert(country.frozen?, "GeoPlace instance is frozen")
assert(country.name == "Tanzania" && country.name.frozen?, "GeoPlace#name is frozen")
assert(country.code == "TZ" && country.code.frozen?, "GeoPlace#code is frozen")
assert(country.distance.nil?, "GeoPlace#distance defaults to nil")

local = GeoPlace.new(name: "Dar es Salaam", code: "P.PPLA", distance: 0.426)
assert(local.distance == 0.43, "GeoPlace rounds distance to DISTANCE_DECIMALS (2)")

park = GeoPlace.new(name: "Serengeti National Park", code: "L.PRK", distance: 12)
assert(park.distance == 12.0 && park.distance.is_a?(Float), "GeoPlace coerces Integer distance to Float")

blank_code = GeoPlace.new(name: "Unnamed Ridge", code: "   ")
assert(blank_code.code.nil?, "GeoPlace normalizes blank code to nil")
puts "PASS [GeoPlace construction]: immutability, blank-code normalization, and distance rounding verified"

# 2. Validation guardrails
assert_raises(Mtaani::MinorError, "Rejects nil name") { GeoPlace.new(name: nil) }
assert_raises(Mtaani::MinorError, "Rejects blank name") { GeoPlace.new(name: "  ") }
assert_raises(Mtaani::MinorError, "Rejects non-String name") { GeoPlace.new(name: 123) }
assert_raises(Mtaani::MinorError, "Rejects non-String code") { GeoPlace.new(name: "Test", code: 42) }
assert_raises(Mtaani::MinorError, "Rejects negative distance") { GeoPlace.new(name: "Test", distance: -0.5) }
assert_raises(Mtaani::MinorError, "Rejects non-numeric distance") { GeoPlace.new(name: "Test", distance: "near") }
assert_raises(Mtaani::MinorError, "Rejects invalid format") { country.to_h(format: :bogus) }
puts "PASS [GeoPlace validation]: invalid attributes and formats raise Mtaani::MinorError"

# 3. Format projections (:short, :long, :full, :debug) across #to_h, #to_s, and #to_json
assert(country.to_h(format: :short) == "TZ", ":short returns ISO alpha-2 code when present")
assert(local.to_h(format: :short) == "Dar", ":short falls back to first word of name for non-ISO code")
assert(park.to_h(format: :short) == "Serengeti", ":short falls back to first word for multi-word park")

assert(country.to_h(format: :long) == "Tanzania", ":long returns full name for country")
assert(local.to_h(format: :long) == "Dar es Salaam", ":long returns full name for local place")

assert(local.to_h(format: :full) == { name: "Dar es Salaam", code: "P.PPLA", distance: 0.43 }, ":full returns attribute hash")

debug_h = local.to_h(format: :debug)
assert(debug_h[:class] == "Mtaani::GeoPlace" && debug_h[:frozen] == true, ":debug includes class and frozen metadata")
assert(debug_h[:name] == "Dar es Salaam" && debug_h[:distance] == 0.43, ":debug includes attributes")

assert(country.to_s(format: :short) == "TZ", "#to_s(:short) returns String")
assert(local.to_s(format: :long) == "Dar es Salaam", "#to_s(:long) returns String")
assert(local.to_s(format: :full) == "Dar es Salaam (P.PPLA, 0.43 km)", "#to_s(:full) formats details")
assert(local.to_s(format: :debug).start_with?("[Mtaani::GeoPlace]"), "#to_s(:debug) prefixes class name")

parsed_json = JSON.parse(local.to_json(format: :full))
assert(parsed_json == { "name" => "Dar es Salaam", "code" => "P.PPLA", "distance" => 0.43 }, "#to_json(:full) serializes cleanly")
puts "PASS [GeoPlace formats]: #to_h, #to_s, and #to_json verified across :short, :long, :full, :debug"
