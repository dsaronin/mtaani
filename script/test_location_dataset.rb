#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../app/location_dataset"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

dataset = Mtaani::LocationDataset.new

# 1. Stubbed locate_in_dataset returns frozen LocationData with dummy administrative GeoData
query  = Mtaani::LocationData.new_from_params({ lat: 38.77408, lon: -120.29631, precision: 5 })
result = dataset.locate_in_dataset(query)
geo    = result.geo_data

assert(result.is_a?(Mtaani::LocationData) && result.frozen?, "returns frozen LocationData")
assert(geo.is_a?(Mtaani::GeoData) && geo.matched?, "stubbed geo_data reports matched? == true")
assert(geo.nation == [Mtaani::GeoPlace.new(name: "United States", code: "US")], "populates stubbed nation slot")
assert(geo.region == [Mtaani::GeoPlace.new(name: "California", code: "CA")], "populates stubbed region slot")
assert(geo.admins == [Mtaani::GeoPlace.new(name: "Alameda County", code: "001")], "populates stubbed admins slot")
assert(geo.local == [], "leaves local slot empty in stub")
assert(geo.features == [], "leaves features slot empty in stub")
puts "PASS [LocationDataset stub]: returns dummy nation, region, and admins GeoPlace entries"
