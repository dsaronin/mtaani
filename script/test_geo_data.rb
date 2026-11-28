#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require_relative "../config/boot"
require_relative "../lib/mtaani/geo_data"

GeoData   = Mtaani::GeoData
Constants = Mtaani::Environ::Constants

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

# 1. Verify Constants update (:short default, all 4 modes present)
assert(Constants::FORMAT_MODES == %i[short long full debug], "FORMAT_MODES includes :short, :long, :full, :debug")
assert(Constants::DEFAULT_FORMAT == :short, "DEFAULT_FORMAT is :short")
puts "PASS [constants]: FORMAT_MODES & DEFAULT_FORMAT (:short) verified"

# 2. Verify Null Object (GeoData.empty) & predicates
empty_a = GeoData.empty
empty_b = GeoData.empty
assert(empty_a.equal?(empty_b), "GeoData.empty returns singleton frozen instance")
assert(empty_a.frozen? && empty_a.is_a?(Data), "GeoData.empty is frozen Data object")
assert(empty_a.empty? == true, "GeoData.empty reports empty? == true")
assert(empty_a.matched? == false, "GeoData.empty reports matched? == false")
puts "PASS [empty]: Null Object singleton & predicates verified"

# 3. Verify all 4 format modes on empty GeoData (#to_h, #to_json, #to_s)
assert(empty_a.to_h == { local: nil, region: nil, nation: nil }, "Empty :short #to_h")
assert(empty_a.to_h(format: :long) == { local: nil, region: nil, nation: nil }, "Empty :long #to_h")
assert(
  empty_a.to_h(format: :full) == { nation: nil, region: nil, admins: [], local: nil, features: [] },
  "Empty :full #to_h"
)
empty_debug = empty_a.to_h(format: :debug)
assert(empty_debug[:empty] == true && empty_debug[:frozen] == true, "Empty :debug #to_h")

%i[short long full debug].each do |fmt|
  parsed = JSON.parse(empty_a.to_json(format: fmt))
  assert(parsed.is_a?(Hash), "Empty #to_json(format: #{fmt}) produces valid JSON object")
  rendered = empty_a.to_s(format: fmt)
  assert(rendered.include?("MTAANI GeoData (#{fmt})"), "Empty #to_s(format: #{fmt}) includes header")
end
puts "PASS [empty formats]: :short, :long, :full, :debug handled cleanly on GeoData.empty"

# 4. Verify populated construction, deep immutability, and caller mutation isolation
raw_nation   = { code: "US", name: "United States" }
raw_region   = { code: "CA", name: "California" }
raw_admins   = [{ level: 2, code: "017", name: "El Dorado County" }]
raw_local    = {
  source: "populated_places",
  geonameid: 5364104,
  name: "Kyburz",
  feature_class: "P",
  feature_code: "PPL",
  distance_km: 0.42
}
raw_features = [
  {
    geonameid: 5345860,
    name: "Eldorado National Forest",
    feature_class: "L",
    feature_code: "RESF",
    distance_km: 1.15
  }
]

geo = GeoData.new(
  nation:   raw_nation,
  region:   raw_region,
  admins:   raw_admins,
  local:    raw_local,
  features: raw_features
)

# Mutate caller inputs after construction to verify defensive copy + deep freeze
raw_nation[:name] = "MUTATED"
raw_admins << { level: 3, name: "Injected" }
raw_features.first[:name] = "MUTATED FEATURE"

assert(geo.frozen?, "GeoData instance is frozen")
assert(geo.nation.frozen? && geo.nation[:name] == "United States", "nation is deeply frozen and isolated")
assert(geo.region.frozen?, "region is deeply frozen")
assert(geo.admins.frozen? && geo.admins.first.frozen? && geo.admins.size == 1, "admins is deeply frozen and isolated")
assert(geo.local.frozen?, "local is deeply frozen")
assert(geo.features.frozen? && geo.features.first.frozen?, "features is deeply frozen and isolated")
assert(geo.empty? == false && geo.matched? == true, "Populated GeoData reports matched? == true")
puts "PASS [immutability]: deep freeze & defensive isolation verified"

# 5. Verify all 4 format modes on populated GeoData
assert(
  geo.to_h == { local: "Kyburz", region: "CA", nation: "US" },
  "Default (:short) #to_h extracts local name + region/nation codes"
)
assert(
  geo.to_h(format: :long) == { local: "Kyburz", region: "California", nation: "United States" },
  ":long #to_h extracts full names without codes"
)

full_h = geo.to_h(format: :full)
assert(full_h.keys == %i[nation region admins local features], ":full #to_h returns all 5 dataset fields")
assert(full_h[:local][:geonameid] == 5364104, ":full #to_h preserves local metadata")
assert(full_h[:features].first[:name] == "Eldorado National Forest", ":full #to_h preserves features")

debug_h = geo.to_h(format: :debug)
assert(debug_h[:class] == "Mtaani::GeoData" && debug_h[:empty] == false && debug_h[:frozen] == true, ":debug #to_h includes diagnostics")

# Verify #to_json and #to_s for each format
short_json = JSON.parse(geo.to_json)
assert(short_json == { "local" => "Kyburz", "region" => "CA", "nation" => "US" }, "Default #to_json matches :short")

long_json = JSON.parse(geo.to_json(format: :long))
assert(long_json == { "local" => "Kyburz", "region" => "California", "nation" => "United States" }, "#to_json(format: :long)")

full_json = JSON.parse(geo.to_json(format: :full))
assert(full_json["admins"].first["name"] == "El Dorado County", "#to_json(format: :full)")

debug_str = geo.to_s(format: :debug)
assert(debug_str.include?("MTAANI GeoData (debug)") && debug_str.include?("inspect:"), "#to_s(format: :debug) includes inspect dump")
puts "PASS [formats]: :short, :long, :full, :debug verified across #to_h, #to_json, #to_s"
puts geo.to_s(format: :short)
puts geo.to_s(format: :long)

# 6. Verify invalid format raises Mtaani::MinorError
assert_raises(Mtaani::MinorError, "#to_h rejects invalid format") { geo.to_h(format: :xml) }
assert_raises(Mtaani::MinorError, "#to_json rejects invalid format") { geo.to_json(format: :xml) }
assert_raises(Mtaani::MinorError, "#to_s rejects invalid format") { geo.to_s(format: :xml) }
puts "PASS [validation]: invalid format raises Mtaani::MinorError"
