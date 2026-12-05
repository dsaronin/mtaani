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
  attr_reader :calls

  def initialize(geo_pops)
    @geo_pops = geo_pops
    @calls    = []
  end

  def pop_spatial(target_geotag, radius_km:)
    @calls << { target_geotag: target_geotag, radius_km: radius_km }
    @geo_pops
  end
end

def offset_tag(origin, dx_km:, dy_km:)
  cos_lat = Math.cos(origin.lat * Mtaani::Environ::Constants::DEG_TO_RAD)
  lat     = origin.lat + (dy_km / Mtaani::Environ::Constants::KM_PER_DEGREE_LAT)
  lon     = origin.lon + (dx_km / (Mtaani::Environ::Constants::KM_PER_DEGREE_LAT * cos_lat))
  Mtaani::GeoTag.new(lat: lat, lon: lon)
end

origin = Mtaani::GeoTag.new_from_raw(37.8044, -122.2712)

# 1. Single envelope call, immutability, and concentric pop_matrix accumulation
pops = [
  Mtaani::GeoPop.new(geotag: offset_tag(origin, dx_km: 0.0, dy_km: 3.0), population: 100_000),  # <= 5 km
  Mtaani::GeoPop.new(geotag: offset_tag(origin, dx_km: 0.0, dy_km: 8.0), population: 50_000),   # <= 10 km
  Mtaani::GeoPop.new(geotag: offset_tag(origin, dx_km: 0.0, dy_km: 15.0), population: 25_000),  # <= 20 km
  Mtaani::GeoPop.new(geotag: offset_tag(origin, dx_km: 0.0, dy_km: 45.0), population: 10_000)   # <= 60 km
]
stub  = StubGeoProbe.new(pops)
radar = Mtaani::GeopopRadar.new(origin, probe: stub)

assert(radar.frozen?, "Expected GeopopRadar instance to be frozen")
assert(stub.calls.size == 1, "Expected exactly 1 pop_spatial call, got #{stub.calls.size}")
assert(stub.calls.first[:radius_km] == 60.0, "Expected MAX_ENVELOPE_KM 60.0, got #{stub.calls.first[:radius_km]}")
assert(radar.pop_matrix == [100_000, 150_000, 175_000, 185_000], "Unexpected pop_matrix: #{radar.pop_matrix.inspect}")
assert_in_delta(radar.center_log_mass, Math.log10(175_001.0), 1e-6, "Unexpected center_log_mass")
puts "PASS [GeopopRadar]: immutability, single envelope query, and concentric pop_matrix verified"

# 2. Hexagonal vertex projection and cosine-latitude scaling
# Placing a settlement at vertex k=0 (30 km East) and k=1 (30 km at 60 deg)
v0_tag = offset_tag(origin, dx_km: 30.0, dy_km: 0.0)
v1_tag = offset_tag(origin, dx_km: 30.0 * Math.cos(Math::PI / 3.0), dy_km: 30.0 * Math.sin(Math::PI / 3.0))
hex_radar = Mtaani::GeopopRadar.new(
  origin,
  probe: StubGeoProbe.new([
    Mtaani::GeoPop.new(geotag: v0_tag, population: 99_999),
    Mtaani::GeoPop.new(geotag: v1_tag, population: 9_999)
  ])
)
assert_in_delta(hex_radar.vertex_log_masses[0], 5.0, 1e-6, "Expected vertex 0 log mass 5.0")
assert_in_delta(hex_radar.vertex_log_masses[1], 4.0, 1e-6, "Expected vertex 1 log mass 4.0")
assert(hex_radar.vertex_log_masses[2..5].all?(&:zero?), "Expected vertices 2..5 log mass 0.0")
puts "PASS [GeopopRadar]: hexagonal GeoTag vertex projection and cosine-latitude scaling verified"

# 3. Compass bearing accuracy (0 deg N, 90 deg E, 180 deg S, 270 deg W)
bearing_cases = [
  { label: "North", dx: 0.0,   dy: 30.0,  expected: 0.0 },
  { label: "East",  dx: 30.0,  dy: 0.0,   expected: 90.0 },
  { label: "South", dx: 0.0,   dy: -30.0, expected: 180.0 },
  { label: "West",  dx: -30.0, dy: 0.0,   expected: 270.0 }
]
bearing_cases.each do |bc|
  gp = Mtaani::GeoPop.new(geotag: offset_tag(origin, dx_km: bc[:dx], dy_km: bc[:dy]), population: 500_000)
  br = Mtaani::GeopopRadar.new(origin, probe: StubGeoProbe.new([gp]))
  diff = ((br.gradient_bearing_deg - bc[:expected] + 180.0) % 360.0) - 180.0
  assert(diff.abs < 1e-4, "Expected #{bc[:label]} bearing #{bc[:expected]}, got #{br.gradient_bearing_deg}")
end
puts "PASS [GeopopRadar]: compass gradient bearings (0, 90, 180, 270 deg) verified"

# 4. Five population_density classifications, Laplacian bounds, and prefer_landmark?
# 4a. :urban (concentrated center peak -> negative Laplacian)
urban_radar = Mtaani::GeopopRadar.new(
  origin,
  probe: StubGeoProbe.new([Mtaani::GeoPop.new(geotag: origin, population: 500_000)])
)
assert(urban_radar.population_density == :urban, "Expected :urban, got #{urban_radar.population_density}")
assert(urban_radar.normalized_laplacian < 0.0 && urban_radar.normalized_laplacian >= -1.0, "Expected negative bounded normalized_laplacian for :urban")
assert(urban_radar.raw_laplacian < 0.0, "Expected negative raw_laplacian for :urban")
assert(!urban_radar.prefer_landmark?, "Expected prefer_landmark? == false for :urban")

# 4b. :suburban (uniform plateau across center and all 6 vertices -> ~0 Laplacian)
plateau_pops = [origin, *Mtaani::Environ::Constants::HEX_ANGLES_RAD.map do |theta|
  offset_tag(origin, dx_km: 30.0 * Math.cos(theta), dy_km: 30.0 * Math.sin(theta))
end].map { |tag| Mtaani::GeoPop.new(geotag: tag, population: 60_000) }
suburban_radar = Mtaani::GeopopRadar.new(origin, probe: StubGeoProbe.new(plateau_pops))
assert(suburban_radar.population_density == :suburban, "Expected :suburban, got #{suburban_radar.population_density}")
assert_in_delta(suburban_radar.normalized_laplacian, 0.0, 1e-6, "Expected ~0 normalized_laplacian for uniform plateau")
assert(!suburban_radar.prefer_landmark?, "Expected prefer_landmark? == false for :suburban")

# 4c. :urban_fringe (empty center, heavy one-sided urban mass to SSW -> positive Laplacian & high asymmetry)
fringe_pops = [
  Mtaani::GeoPop.new(geotag: offset_tag(origin, dx_km: -15.0, dy_km: -26.0), population: 1_500_000),
  Mtaani::GeoPop.new(geotag: offset_tag(origin, dx_km: 15.0,  dy_km: -26.0), population: 800_000)
]
fringe_radar = Mtaani::GeopopRadar.new(origin, probe: StubGeoProbe.new(fringe_pops))
assert(fringe_radar.population_density == :urban_fringe, "Expected :urban_fringe, got #{fringe_radar.population_density}")
assert(fringe_radar.normalized_laplacian >= 0.35 && fringe_radar.normalized_laplacian <= 1.0, "Expected positive bounded normalized_laplacian for :urban_fringe")
assert(fringe_radar.vertex_asymmetry >= 0.40, "Expected high vertex_asymmetry for :urban_fringe")
assert(fringe_radar.prefer_landmark?, "Expected prefer_landmark? == true for :urban_fringe")

# 4d. :rural (sparse regional town at 55 km, outside 20 km stencil disks, inside 60 km envelope)
rural_radar = Mtaani::GeopopRadar.new(
  origin,
  probe: StubGeoProbe.new([Mtaani::GeoPop.new(geotag: offset_tag(origin, dx_km: 0.0, dy_km: 55.0), population: 5_000)])
)
assert(rural_radar.population_density == :rural, "Expected :rural, got #{rural_radar.population_density}")
assert(!rural_radar.prefer_landmark?, "Expected prefer_landmark? == false for :rural")

# 4e. :desolate (no population within 60 km)
desolate_radar = Mtaani::GeopopRadar.new(origin, probe: StubGeoProbe.new([]))
assert(desolate_radar.population_density == :desolate, "Expected :desolate, got #{desolate_radar.population_density}")
assert(desolate_radar.normalized_laplacian == 0.0, "Expected 0.0 normalized_laplacian for empty field")
assert(desolate_radar.gradient_bearing_deg == 0.0, "Expected 0.0 bearing when gradient_magnitude is zero")
assert(desolate_radar.prefer_landmark?, "Expected prefer_landmark? == true for :desolate")
assert(desolate_radar.to_h[:population_density] == :desolate, "Expected #to_h serialization")
puts "PASS [GeopopRadar]: all 5 population_density regimes, Laplacian bounds, and prefer_landmark? verified"

# 5. Error handling
assert_raises(Mtaani::MinorError, "Expected MinorError for non-GeoTag input") do
  Mtaani::GeopopRadar.new([37.8044, -122.2712], probe: stub)
end
assert_raises(Mtaani::MinorError, "Expected MinorError for invalid probe") do
  Mtaani::GeopopRadar.new(origin, probe: Object.new)
end
puts "PASS [GeopopRadar]: input validation and Mtaani::MinorError handling verified"
