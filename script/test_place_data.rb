#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../lib/mtaani/found_place"

GeoTag     = Mtaani::GeoTag
PlaceData  = Mtaani::PlaceData
FoundPlace = Mtaani::FoundPlace

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

# 1. PlaceData construction, optional admin defaults, immutability, #to_h, #to_s
kyburz = PlaceData.new(
  geotag: GeoTag.new(lat: 38.77408, lon: -120.29631),
  item_name: "Kyburz",
  item_code: "P.PPL",
  country_code: "US",
  admin1_code: "CA",
  admin2_code: "017"
)

assert(kyburz.frozen?, "PlaceData instance is frozen")
assert(kyburz.item_name == "Kyburz" && kyburz.item_code == "P.PPL", "PlaceData exposes item_name and item_code")
assert(kyburz.country_code == "US" && kyburz.admin1_code == "CA" && kyburz.admin2_code == "017", "PlaceData exposes admin codes")
assert(
  kyburz.to_h == {
    geotag: { lat: 38.77408, lon: -120.29631 },
    item_name: "Kyburz",
    item_code: "P.PPL",
    country_code: "US",
    admin1_code: "CA",
    admin2_code: "017"
  },
  "PlaceData#to_h serializes geotag and fields"
)
assert(kyburz.to_s == "Kyburz [P.PPL] (US.CA.017) @ (38.77408, -120.29631)", "PlaceData#to_s formats summary")

ocean_feature = PlaceData.new(
  geotag: GeoTag.new(lat: 37.8000, lon: -122.4000),
  item_name: "San Francisco Bay",
  item_code: "H.BAY",
  country_code: "US"
)
assert(ocean_feature.admin1_code.nil? && ocean_feature.admin2_code.nil?, "PlaceData defaults admin1_code and admin2_code to nil")
assert(ocean_feature.to_s == "San Francisco Bay [H.BAY] (US) @ (37.8, -122.4)", "PlaceData#to_s omits nil admin codes")
puts "PASS [PlaceData]: immutability, defaults, #to_h, and #to_s verified"

# 2. FoundPlace.empty sentinel and predicates
empty_fp = FoundPlace.empty
assert(empty_fp.frozen?, "FoundPlace.empty is frozen")
assert(empty_fp.equal?(FoundPlace.empty), "FoundPlace.empty returns canonical singleton")
assert(empty_fp.local.nil? && empty_fp.features.empty? && empty_fp.features.frozen?, "FoundPlace.empty has nil local and frozen empty features")
assert(empty_fp.empty? && !empty_fp.matched?, "FoundPlace.empty predicates (#empty? / #matched?)")
assert(empty_fp.to_h == { local: nil, features: [] }, "FoundPlace.empty#to_h")
assert(empty_fp.to_s == "FoundPlace: empty", "FoundPlace.empty#to_s")
puts "PASS [FoundPlace.empty]: singleton, predicates, #to_h, and #to_s verified"

# 3. FoundPlace populated with local + features and feature-only cases
river = PlaceData.new(
  geotag: GeoTag.new(lat: 38.77465, lon: -120.29602),
  item_name: "South Fork American River",
  item_code: "H.STM",
  country_code: "US",
  admin1_code: "CA",
  admin2_code: "017"
)

raw_list = [river]
matched_fp = FoundPlace.new(local: kyburz, features: raw_list)
assert(matched_fp.frozen? && matched_fp.features.frozen?, "Matched FoundPlace and its features list are frozen")
assert(!matched_fp.features.equal?(raw_list), "FoundPlace defensively duplicates incoming features array")
assert(matched_fp.matched? && !matched_fp.empty?, "Matched FoundPlace predicates (#matched? / #empty?)")
assert(matched_fp.to_h == { local: kyburz.to_h, features: [river.to_h] }, "Matched FoundPlace#to_h")
assert(matched_fp.to_s.include?("local: Kyburz") && matched_fp.to_s.include?("- South Fork American River"), "Matched FoundPlace#to_s")

feature_only_fp = FoundPlace.new(features: [ocean_feature])
assert(feature_only_fp.local.nil? && feature_only_fp.matched? && !feature_only_fp.empty?, "Feature-only FoundPlace is matched")
assert(feature_only_fp.to_s.include?("local: none"), "Feature-only FoundPlace#to_s renders local: none")
puts "PASS [FoundPlace matched]: local+features, feature-only, defensive freeze, #to_h, and #to_s verified"
