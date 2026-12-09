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

# 2. Persistence round-trip, #populated?, #geotag, #item_code, and #to_place_data projection
  kyburz = Place.create!(
    geonameid: 5364112,
    name: "Kyburz",
    feature_class: "P",
    feature_code: "PPL",
    domain: 4,
    subtype_weight: 90,
    country_code: "US",
    admin1_code: "CA",
    admin2_code: "017",
    population: 167,
    latitude: 38.77408,
    longitude: -120.29631
  )

  reloaded = Place.find(5364112)
  assert(reloaded.populated?, "Place#populated? returns true for P.* records")
  assert(reloaded.subtype_weight == 90, "Place persists subtype_weight")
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
puts "PASS [Place#to_place_data]: persistence round-trip, #populated?, #geotag, #item_code, and PlaceData projection verified"

  # 3. R*Tree spatial query class methods (populated_in_box, settlement_spots_in_box, non_stream_candidates_in_box)
  conn = Mtaani::Database.connection
  conn.execute("INSERT INTO admin1_regions (code, country_code, admin1_code, name) VALUES ('US.CA', 'US', 'CA', 'California');")
  conn.execute("INSERT INTO admin2_divisions (code, country_code, admin1_code, admin2_code, name) VALUES ('US.CA.017', 'US', 'CA', '017', 'El Dorado County');")

  fixtures = [
    [5364112, "Kyburz", "P", "PPL", 4, 90, "US", "CA", "017", 167, 38.77408, -120.29631],
    [9000001, "Kyburz Division", "A", "ADM3", 5, 45, "US", "CA", "017", 500, 38.77500, -120.29700],
    [9000002, "Kyburz Post", "S", "BLDG", 2, 0, "US", "CA", "017", 0, 38.77420, -120.29650],
    [9000003, "American River", "H", "STM", 3, 0, "US", "CA", "017", 0, 38.77450, -120.29600]
  ]
  fixtures.each do |id, name, f_class, f_code, dom, wt, cc, a1, a2, pop, lat, lon|
    conn.execute(<<~SQL)
      INSERT OR REPLACE INTO places (geonameid, name, feature_class, feature_code, domain, subtype_weight, country_code, admin1_code, admin2_code, population, latitude, longitude)
      VALUES (#{id}, #{conn.quote(name)}, '#{f_class}', '#{f_code}', #{dom}, #{wt}, '#{cc}', '#{a1}', '#{a2}', #{pop}, #{lat}, #{lon});
    SQL
    conn.execute(<<~SQL)
      INSERT OR REPLACE INTO places_rtree (id, min_lat, max_lat, min_lon, max_lon)
      VALUES (#{id}, #{lat}, #{lat}, #{lon}, #{lon});
    SQL
  end

  bbox = GeoTag.new(lat: 38.77408, lon: -120.29631).bounding_box(5.0)

  pop_rows = Place.populated_in_box(bbox)
  assert(pop_rows.map(&:name).sort == ["Kyburz", "Kyburz Division"], "populated_in_box returns P.PPL* and A.ADM3 with pop > 0")

  spot_rows = Place.settlement_spots_in_box(bbox)
  assert(spot_rows.size == 1, "settlement_spots_in_box returns matching S.* structure rows")

  cand_rows = Place.non_stream_candidates_in_box(bbox)
  assert(cand_rows.map(&:name).sort == ["Kyburz", "Kyburz Division", "Kyburz Post"], "non_stream_candidates_in_box excludes H.STM")
  kyburz_cand = cand_rows.find { |r| r.name == "Kyburz" }
  assert(kyburz_cand.admin1_name == "California" && kyburz_cand.admin2_name == "El Dorado County", "non_stream_candidates_in_box joins admin1/admin2 names")
  puts "PASS [Place spatial queries]: populated_in_box, settlement_spots_in_box, and non_stream_candidates_in_box verified"
ensure
  Mtaani::Database.disconnect!
end
