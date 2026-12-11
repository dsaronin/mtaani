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
  attr_reader :spatial_calls, :spot_calls, :nearest_calls

  def initialize(geo_pops, spot_counts_map = {}, nearest_geo_pop: nil)
    @geo_pops        = geo_pops
    @spot_counts_map = spot_counts_map
    @nearest_geo_pop = nearest_geo_pop
    @spatial_calls   = []
    @spot_calls      = []
    @nearest_calls   = []
  end

  def nearest_settlement(target_geotag, radius_km: 15.0)
    @nearest_calls << { target_geotag: target_geotag, radius_km: radius_km }
    return nil if @nearest_geo_pop.nil?

    target_geotag.distance_to(@nearest_geo_pop.geotag) <= radius_km ? @nearest_geo_pop : nil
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

# 3. @5 == 0 S.* structure pinhole queries, nil arrow on empty lenses, and #to_h serialization
assert(hex_radar.center_lens.spot_count_5km == 4, "Expected X@5 spot_count_5km == 4, got #{hex_radar.center_lens.spot_count_5km}")
j3 = hex_radar.hex_lenses[3] # South (180 deg) — empty population
assert(j3.pops == [0, 0, 0], "Expected empty J3 pops")
assert(j3.spot_count_5km == 7, "Expected J3@5 spot_count_5km == 7, got #{j3.spot_count_5km}")
assert(j3.arrow.nil?, "Expected nil GravityArrow on empty J3 lens")

serialized = hex_radar.to_h
assert(serialized[:hex_lenses].size == 6, "Expected #to_h serialization with 6 hex_lenses")
assert(!serialized.key?(:raw_laplacian) && !serialized.key?(:vertex_asymmetry), "Expected deprecated Laplacian keys removed from #to_h")
puts "PASS [GeopopRadar]: batched @5 == 0 S.* structure pinhole counts, empty-lens nil arrows, and #to_h verified"

# 4. Error handling
assert_raises(Mtaani::MinorError, "Expected MinorError for non-GeoTag target") do
  Mtaani::GeopopRadar.new([37.8044, -122.2712], probe: stub)
end
assert_raises(Mtaani::MinorError, "Expected MinorError for invalid probe") do
  Mtaani::GeopopRadar.new(origin, probe: Object.new)
end
puts "PASS [GeopopRadar]: input validation and Mtaani::MinorError handling verified"

# 5. 5 km local_arrow: populated largest-by-pop within 5 km vs. 20 km regional arrow, and zero-pop fallback
local_pops = [
  Mtaani::GeoPop.new(name: "Near Hamlet",  geotag: offset_tag(origin, dx_km: 0.0, dy_km: 0.5),  population: 5_000),
  Mtaani::GeoPop.new(name: "Local Town",   geotag: offset_tag(origin, dx_km: 0.0, dy_km: 3.5),  population: 19_000),
  Mtaani::GeoPop.new(name: "Nearby Metro", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 11.4), population: 419_000)
]
local_radar = Mtaani::GeopopRadar.new(origin, probe: StubGeoProbe.new(local_pops))
assert(local_radar.center_lens.arrow.name == "Nearby Metro", "Expected 20 km arrow to anchor to Nearby Metro")
assert(local_radar.center_lens.local_arrow.name == "Local Town", "Expected 5 km local_arrow to pick largest populated item within 5 km (Local Town), got #{local_radar.center_lens.local_arrow&.name}")
assert(local_radar.hex_lenses.all? { |lens| lens.local_arrow.nil? }, "Expected nil local_arrow on all hex_lenses")

zero_pop_anchor = Mtaani::GeoPop.new(name: "Mombo", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 0.2), population: 0)
remote_pops     = [
  Mtaani::GeoPop.new(name: "Distant Town", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 11.1), population: 34_000)
]
zero_stub  = StubGeoProbe.new(remote_pops, {}, nearest_geo_pop: zero_pop_anchor)
zero_radar = Mtaani::GeopopRadar.new(origin, probe: zero_stub)
assert(zero_radar.center_lens.arrow.name == "Distant Town", "Expected 20 km arrow to anchor to Distant Town")
assert(zero_radar.center_lens.local_arrow.name == "Mombo", "Expected 5 km local_arrow fallback to Mombo")
assert(zero_radar.center_lens.local_arrow.population.zero?, "Expected zero population on fallback local_arrow")
assert(zero_radar.center_lens.local_arrow.weight == 1, "Expected minimum weight (1) on zero-pop fallback local_arrow")
assert(zero_stub.nearest_calls.any? { |c| c[:radius_km] == 5.0 }, "Expected nearest_settlement queried with radius_km: 5.0")

empty_local_radar = Mtaani::GeopopRadar.new(origin, probe: StubGeoProbe.new(remote_pops))
assert(empty_local_radar.center_lens.local_arrow.nil?, "Expected nil local_arrow when no settlement exists within 5 km")
puts "PASS [GeopopRadar]: 5 km local_arrow populated selection and zero-pop fallback verified"
