#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../db/schema"
require_relative "../lib/mtaani/database"
require_relative "../lib/mtaani/location_data"
require_relative "../app/models/place"

Place        = Mtaani::Place
GeoTag       = Mtaani::GeoTag
PlaceData    = Mtaani::PlaceData
FoundPlace   = Mtaani::FoundPlace
LocationData = Mtaani::LocationData

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

begin
  Mtaani::Database.connect!(db_path: ":memory:")
  Mtaani::Schema.create_all!

  # 1. Table and primary key mapping
  assert(Place.table_name == "places", "Place maps to places table")
  assert(Place.primary_key == "geonameid", "Place primary key is geonameid")
  puts "PASS [Place schema]: table_name=places, primary_key=geonameid"

  # 2. Persistence round-trip, #geotag, #item_code, and #to_place_data projection
  kyburz = Place.create!(
    geonameid: 5364112,
    name: "Kyburz",
    feature_class: "P",
    feature_code: "PPL",
    noise_tier: 2,
    priority_weight: 50,
    country_code: "US",
    admin1_code: "CA",
    admin2_code: "017",
    population: 167,
    latitude: 38.77408,
    longitude: -120.29631
  )

  reloaded = Place.find(5364112)
  assert(reloaded.geotag == GeoTag.new(lat: 38.77408, lon: -120.29631), "Place#geotag builds GeoTag from latitude/longitude")
  assert(reloaded.item_code == "P.PPL", "Place#item_code formats feature_class.feature_code")

  pd = reloaded.to_place_data
  assert(pd.is_a?(PlaceData) && pd.frozen?, "Place#to_place_data returns frozen PlaceData")
  assert(
    pd == PlaceData.new(
      geotag: GeoTag.new(lat: 38.77408, lon: -120.29631),
      item_name: "Kyburz",
      item_code: "P.PPL",
      country_code: "US",
      admin1_code: "CA",
      admin2_code: "017"
    ),
    "Place#to_place_data preserves all fields accurately"
  )
  puts "PASS [Place#to_place_data]: persistence round-trip, #geotag, #item_code, and PlaceData projection verified"

  # 3. Skeletal Place.locate returns FoundPlace.empty
  query = LocationData.new_from_params({ lat: "38.7741", lon: "-120.2961" })
  found = Place.locate(query)
  assert(found.equal?(FoundPlace.empty) && found.empty?, "Skeletal Place.locate returns FoundPlace.empty")
  puts "PASS [Place.locate]: skeletal stub returns FoundPlace.empty"
ensure
  Mtaani::Database.disconnect!
end
