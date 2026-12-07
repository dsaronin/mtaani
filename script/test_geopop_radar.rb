#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../app/geopop_radar"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_in_delta(actual, expected, delta, message)
  assert((actual - expected).abs <= delta, "#{message} (expected #{expected} +/- #{delta}, got #{actual})")
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

class StubGeoProbe
  attr_reader :spatial_calls, :spot_calls

  def initialize(geo_pops, spot_counts_map = {})
    @geo_pops        = geo_pops
    @spot_counts_map = spot_counts_map
    @spatial_calls   = []
    @spot_calls      = []
  end

  def pop_spatial(target_geotag, radius_km:)
    @spatial_calls << { target_geotag: target_geotag, radius_km: radius_km }
    @geo_pops
  end

  def spot_counts_within(geotags, radius_km:)
    @spot_calls << { geotags: geotags, radius_km: radius_km }
    geotags.each_with_object({}) do |tag, acc|
      match    = @spot_counts_map.find { |k, _v| k.distance_to(tag) < 0.05 }
      acc[tag] = match ? match[1] : 0
    end
  end
end

def offset_tag(origin, dx_km:, dy_km:)
  cos_lat = Math.cos(origin.lat * Mtaani::Environ::Constants::DEG_TO_RAD)
  lat     = origin.lat + (dy_km / Mtaani::Environ::Constants::KM_PER_DEGREE_LAT)
  lon     = origin.lon + (dx_km / (Mtaani::Environ::Constants::KM_PER_DEGREE_LAT * cos_lat))
  Mtaani::GeoTag.new(lat: lat, lon: lon)
end

origin = Mtaani::GeoTag.new_from_raw(37.8044, -122.2712)

# 1. Single Z-envelope query, immutability, X lens [5,10,20,60], areal densities, and Z-capture ratios
pops = [
  Mtaani::GeoPop.new(name: "Core City",    geotag: offset_tag(origin, dx_km: 0.0, dy_km: 3.0),  population: 100_000),
  Mtaani::GeoPop.new(name: "Inner Town",   geotag: offset_tag(origin, dx_km: 0.0, dy_km: 8.0),  population: 50_000),
  Mtaani::GeoPop.new(name: "Mid Suburb",   geotag: offset_tag(origin, dx_km: 0.0, dy_km: 15.0), population: 25_000),
  Mtaani::GeoPop.new(name: "Outer County", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 45.0), population: 10_000)
]
stub  = StubGeoProbe.new(pops)
radar = Mtaani::GeopopRadar.new(origin, probe: stub)

assert(radar.frozen?, "Expected GeopopRadar instance to be frozen")
assert(stub.spatial_calls.size == 1, "Expected 1 pop_spatial call, got #{stub.spatial_calls.size}")
assert(stub.spatial_calls.first[:radius_km] == 60.0, "Expected 60.0 km Z-envelope")
assert(radar.envelope_pop == 185_000, "Expected envelope_pop 185,000, got #{radar.envelope_pop}")
assert_in_delta(radar.envelope_density, 185_000.0 / (Math::PI * 3600.0), 1e-6, "Unexpected envelope_density")

x_lens = radar.center_lens
assert(x_lens.is_a?(Mtaani::RadarLens) && x_lens.id == :center && x_lens.azimuth_deg.nil?, "Unexpected X center_lens metadata")
assert(x_lens.pops == [100_000, 150_000, 175_000, 185_000], "Unexpected X pops: #{x_lens.pops.inspect}")
assert_in_delta(x_lens.densities[0], 100_000.0 / (Math::PI * 25.0), 1e-6, "Unexpected X@5 density")
assert_in_delta(x_lens.z_capture_ratios[0], 100_000.0 / 185_000.0, 1e-6, "Unexpected X@5 Z-capture ratio")
assert_in_delta(x_lens.z_capture_ratios[3], 1.0, 1e-6, "Expected X@60 Z-capture ratio == 1.0")
assert(x_lens.spot_count_5km.nil?, "Expected nil spot_count_5km when X@5 > 0")
puts "PASS [GeopopRadar]: Z-sphere envelope, immutability, X lens densities, and Z-capture ratios verified"

# 2. Six hexagonal J lenses (30 km spacing, compass azimuths 0..300 deg) and per-lens GravityArrow
j0_center = offset_tag(origin, dx_km: 0.0, dy_km: 30.0) # North (0 deg)
j3_center = offset_tag(origin, dx_km: 0.0, dy_km: -30.0) # South (180 deg)

# Place a dominant city 10 km East of J0 (inside J0@20, ~31.6 km from X) and a smaller town 2 km West of J0
east_anchor = offset_tag(j0_center, dx_km: 10.0, dy_km: 0.0)
west_town   = offset_tag(j0_center, dx_km: -2.0, dy_km: 0.0)
hex_pops    = [
  Mtaani::GeoPop.new(name: "North Basin Metro", geotag: east_anchor, population: 1_000_000),
  Mtaani::GeoPop.new(name: "Ridge Hamlet",      geotag: west_town,   population: 2_000)
]
spot_map  = { origin => 4, j3_center => 7 }
hex_radar = Mtaani::GeopopRadar.new(origin, probe: StubGeoProbe.new(hex_pops, spot_map))

assert(hex_radar.hex_lenses.size == 6, "Expected 6 hex_lenses")
assert(hex_radar.hex_lenses.map(&:azimuth_deg) == [0.0, 60.0, 120.0, 180.0, 240.0, 300.0], "Unexpected hex azimuths")

j0 = hex_radar.hex_lenses[0]
assert(j0.id == :hex_0 && j0.azimuth_deg == 0.0, "Unexpected J0 identity")
assert(j0.pops == [2_000, 1_002_000, 1_002_000], "Unexpected J0 [5,10,20] pops: #{j0.pops.inspect}")
assert(j0.spot_count_5km.nil?, "Expected nil spot_count_5km on J0 because J0@5 > 0")

j0_arrow = j0.arrow
assert(j0_arrow.is_a?(Mtaani::GravityArrow), "Expected GravityArrow on J0")
assert(j0_arrow.name == "North Basin Metro", "Expected J0 arrow anchored to North Basin Metro, got #{j0_arrow.name}")
assert(j0_arrow.population == 1_000_000, "Unexpected arrow population")
assert_in_delta(j0_arrow.distance_km, 10.0, 0.1, "Expected ~10 km from J0 center to North Basin Metro")
assert_in_delta(j0_arrow.bearing_deg, 90.0, 0.5, "Expected ~90 deg (East) bearing from J0 center")
assert(j0_arrow.geotag_delta[:d_lon] > 0.0 && j0_arrow.geotag_delta[:d_lat].abs < 1e-4, "Unexpected geotag_delta")
assert(j0_arrow.weight.between?(35, 50), "Expected moderate-high weight (35..50) for 1M pop at 10 km under inverse-square power law, got #{j0_arrow.weight}")
puts "PASS [GeopopRadar]: hexagonal J lenses and lens-centered GravityArrow vectors verified"

# 3. @5 == 0 S.* structure pinhole queries and nil arrow on empty lenses
assert(hex_radar.center_lens.spot_count_5km == 4, "Expected X@5 spot_count_5km == 4, got #{hex_radar.center_lens.spot_count_5km}")
j3 = hex_radar.hex_lenses[3] # South (180 deg) — empty population
assert(j3.pops == [0, 0, 0], "Expected empty J3 pops")
assert(j3.spot_count_5km == 7, "Expected J3@5 spot_count_5km == 7, got #{j3.spot_count_5km}")
assert(j3.arrow.nil?, "Expected nil GravityArrow on empty J3 lens")
puts "PASS [GeopopRadar]: batched @5 == 0 S.* structure pinhole counts and empty-lens nil arrows verified"

# 4. Retained unjudged diagnostic metrics (center_log_mass, raw_laplacian, normalized_laplacian, vertex_asymmetry)
assert_in_delta(hex_radar.center_log_mass, 0.0, 1e-6, "Expected center_log_mass == 0.0 when X@20 is empty")
assert(hex_radar.raw_laplacian > 0.0, "Expected positive raw_laplacian when outer J lenses hold population")
assert(hex_radar.normalized_laplacian > 0.0 && hex_radar.normalized_laplacian <= 1.0, "Unexpected normalized_laplacian")
assert_in_delta(hex_radar.vertex_asymmetry, 1.0, 1e-6, "Expected vertex_asymmetry == 1.0 when at least one J@20 is empty")
assert(hex_radar.to_h[:hex_lenses].size == 6, "Expected #to_h serialization with 6 hex_lenses")
puts "PASS [GeopopRadar]: retained unjudged diagnostic metrics and #to_h serialization verified"

# 5. Error handling
assert_raises(Mtaani::MinorError, "Expected MinorError for non-GeoTag target") do
  Mtaani::GeopopRadar.new([37.8044, -122.2712], probe: stub)
end
assert_raises(Mtaani::MinorError, "Expected MinorError for invalid probe") do
  Mtaani::GeopopRadar.new(origin, probe: Object.new)
end
puts "PASS [GeopopRadar]: input validation and Mtaani::MinorError handling verified"
