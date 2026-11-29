#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require_relative "../config/boot"
require_relative "../lib/mtaani/geo_data"

GeoData  = Mtaani::GeoData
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

# 1. Empty GeoData state and uniform slot structure
empty_gd = GeoData.empty
assert(empty_gd.frozen?, "GeoData.empty is frozen")
assert(empty_gd.empty?, "GeoData.empty reports empty? == true")
assert(!empty_gd.matched?, "GeoData.empty reports matched? == false")
GeoData.members.each do |slot|
  assert(empty_gd[slot] == [] && empty_gd[slot].frozen?, "Empty slot #{slot} is a frozen empty Array")
  assert(empty_gd[slot.to_s] == [], "String key access gd['#{slot}'] works")
end
assert(empty_gd[:unknown].nil?, "Unknown key returns nil")
puts "PASS [GeoData.empty]: uniform frozen empty slots and #[] access verified"

# 2. Type enforcement on slots and elements
assert_raises(Mtaani::MinorError, "Rejects non-Array slot value") do
  GeoData.new(nation: GeoPlace.new(name: "Tanzania", code: "TZ"))
end
assert_raises(Mtaani::MinorError, "Rejects non-GeoPlace array element") do
  GeoData.new(nation: [{ name: "Tanzania", code: "TZ" }])
end
puts "PASS [GeoData validation]: enforces Array<GeoPlace> across all slots"

# 3. Populated GeoData across all 5 slots and all 4 formats
tz      = GeoPlace.new(name: "Tanzania", code: "TZ")
dsm_reg = GeoPlace.new(name: "Dar es Salaam Region", code: "23")
temeke  = GeoPlace.new(name: "Temeke", code: "0703")
dsm     = GeoPlace.new(name: "Dar es Salaam", code: "P.PPLA", distance: 0.42)
harbour = GeoPlace.new(name: "Dar es Salaam Harbour", code: "H.HBR", distance: 1.15)

gd = GeoData.new(
  nation:   [tz],
  region:   [dsm_reg],
  admins:   [temeke],
  local:    [dsm],
  features: [harbour]
)

assert(gd.matched? && !gd.empty?, "Populated GeoData reports matched? == true")
assert(gd[:nation] == [tz] && gd[:features] == [harbour], "Slot indexing returns GeoPlace arrays")

short_h = gd.to_h(format: :short)
assert(
  short_h == {
    nation:   ["TZ"],
    region:   ["Dar"],
    admins:   ["Temeke"],
    local:    ["Dar"],
    features: ["Dar"]
  },
  ":short projects uniform 5-slot arrays via GeoPlace#to_h(:short)"
)

long_h = gd.to_h(format: :long)
assert(
  long_h == {
    nation:   ["Tanzania"],
    region:   ["Dar es Salaam Region"],
    admins:   ["Temeke"],
    local:    ["Dar es Salaam"],
    features: ["Dar es Salaam Harbour"]
  },
  ":long projects uniform 5-slot arrays via GeoPlace#to_h(:long)"
)

full_h = gd.to_h(format: :full)
assert(full_h[:nation] == [{ name: "Tanzania", code: "TZ", distance: nil }], ":full serializes nation GeoPlace")
assert(full_h[:local] == [{ name: "Dar es Salaam", code: "P.PPLA", distance: 0.42 }], ":full serializes local GeoPlace")

debug_h = gd.to_h(format: :debug)
assert(debug_h[:class] == "Mtaani::GeoData" && debug_h[:empty] == false && debug_h[:frozen] == true, ":debug includes GeoData metadata")
assert(debug_h[:nation].first[:class] == "Mtaani::GeoPlace", ":debug includes GeoPlace metadata")

rendered_s = gd.to_s(format: :long)
assert(rendered_s.is_a?(String) && rendered_s.include?("Tanzania") && rendered_s.include?("Dar es Salaam Harbour"), "#to_s returns formatted String")

parsed_json = JSON.parse(gd.to_json(format: :short))
assert(parsed_json["nation"] == ["TZ"] && parsed_json["local"] == ["Dar"], "#to_json returns valid JSON")
puts "PASS [GeoData formats]: uniform 5-slot #to_h, #to_s, and #to_json verified"
