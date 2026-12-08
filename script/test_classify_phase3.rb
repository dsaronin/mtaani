#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../app/classify"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

class FixtureProbe
  def initialize(geo_pops, spot_counts_map = {})
    @geo_pops        = geo_pops
    @spot_counts_map = spot_counts_map
  end

  def pop_spatial(_target_geotag, radius_km:)
    @geo_pops
  end

  def spot_counts_within(geotags, radius_km:)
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

def lex_from_fixture(origin, pops, spot_map = {})
  radar = Mtaani::GeopopRadar.new(origin, probe: FixtureProbe.new(pops, spot_map))
  Mtaani::Classify.lex_radar(radar)
end

origin = Mtaani::GeoTag.new_from_raw(37.8044, -122.2712)

# 1. Z-Tier strict upper boundary checks
z_cases = [
  [0,         :z_null],
  [1,         :z_sparse],
  [49_999,    :z_sparse],
  [50_000,    :z_rural],
  [199_999,   :z_rural],
  [200_000,   :z_village],
  [699_999,   :z_village],
  [700_000,   :z_town],
  [1_999_999, :z_town],
  [2_000_000, :z_city],
  [4_999_999, :z_city],
  [5_000_000, :z_metro],
  [9_500_000, :z_metro]
]

z_cases.each do |pop_val, expected_z|
  pops = pop_val.zero? ? [] : [Mtaani::GeoPop.new(name: "EnvelopeAnchor", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 55.0), population: pop_val)]
  tokens = lex_from_fixture(origin, pops)
  assert(tokens.z_tier == expected_z, "For pop=#{pop_val}, expected #{expected_z}, got #{tokens.z_tier}")
end
puts "PASS [Phase 3 Z-Lexer]: all 13 strict upper-bound Z_TIER boundaries verified"

# 2. X-Profile precedence & boundary checks
# 2a. X_EMPTY (Pop@5 == 0, Pop@10 == 0, S@5 < 5)
empty_tokens = lex_from_fixture(origin, [], { origin => 4 })
assert(empty_tokens.x_profile == :x_empty, "Expected :x_empty when S@5=4, got #{empty_tokens.x_profile}")

# 2b. X_SHEET_CORE via S_POS override (Pop@5 == 0, Pop@10 == 0, S@5 >= 5)
spos_tokens = lex_from_fixture(origin, [], { origin => 5 })
assert(spos_tokens.x_profile == :x_sheet_core, "Expected :x_sheet_core when Pop@5=0 and S@5=5, got #{spos_tokens.x_profile}")

# 2c. X_FRINGE (Pop@5 == 0, S_NEG, X@10 Z-Cap% >= 50% or Dens@10 >= 500)
fringe_pops = [
  Mtaani::GeoPop.new(name: "NearMetro", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 8.0),  population: 200_000),
  Mtaani::GeoPop.new(name: "OuterTown", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 45.0), population: 100_000)
]
fringe_tokens = lex_from_fixture(origin, fringe_pops, { origin => 2 })
assert(fringe_tokens.x_profile == :x_fringe, "Expected :x_fringe, got #{fringe_tokens.x_profile}")

# 2d. X_POINT_CORE (Dens@5 >= 500 /km2 and Dens@5 > 2.5 * Dens@20)
# 50,000 inside 5 km => Dens@5 = 636.6 /km2, Dens@20 = 39.8 /km2 (ratio = 16.0 > 2.5)
point_pops = [
  Mtaani::GeoPop.new(name: "PointCoreCity", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 1.0), population: 50_000)
]
point_tokens = lex_from_fixture(origin, point_pops)
assert(point_tokens.x_profile == :x_point_core, "Expected :x_point_core, got #{point_tokens.x_profile}")

# 2e. X_SHEET_CORE (Dens@5 >= 100 /km2 and Dens@5 <= 2.5 * Dens@20)
# 20,000 inside 5 km (Dens@5 = 254.6 /km2) + 250,000 at 15 km (Dens@20 = 214.9 /km2 => ratio = 1.18 <= 2.5)
sheet_x_pops = [
  Mtaani::GeoPop.new(name: "LocalDistrict", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 1.0),  population: 20_000),
  Mtaani::GeoPop.new(name: "BasinSprawl",   geotag: offset_tag(origin, dx_km: 0.0, dy_km: 15.0), population: 250_000)
]
sheet_x_tokens = lex_from_fixture(origin, sheet_x_pops)
assert(sheet_x_tokens.x_profile == :x_sheet_core, "Expected :x_sheet_core, got #{sheet_x_tokens.x_profile}")

# 2f. X_SPARSE (0 < Dens@5 < 100 /km2, X@10 Z-Cap% < 50%, S_NEG)
sparse_x_pops = [
  Mtaani::GeoPop.new(name: "Hamlet",      geotag: offset_tag(origin, dx_km: 0.0, dy_km: 2.0),  population: 2_000),
  Mtaani::GeoPop.new(name: "DistantCity", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 45.0), population: 50_000)
]
sparse_x_tokens = lex_from_fixture(origin, sparse_x_pops)
assert(sparse_x_tokens.x_profile == :x_sparse, "Expected :x_sparse, got #{sparse_x_tokens.x_profile}")
puts "PASS [Phase 3 X-Lexer]: x_empty, x_fringe, x_point_core, x_sheet_core (density & S_POS), and x_sparse verified"

# 3. J-Horizon top-down precedence checks
# 3a. J_NULL (all 6 J@20 == 0)
assert(point_tokens.j_horizon == :j_null, "Expected :j_null when all J@20 == 0, got #{point_tokens.j_horizon}")

# 3b. J_SPARSE (max J@20 Dens < 5 /km2 => pop < 6,283 inside 20 km)
j_sparse_pops = [
  Mtaani::GeoPop.new(name: "TinyOutpost", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 30.0), population: 3_000)
]
assert(lex_from_fixture(origin, j_sparse_pops).j_horizon == :j_sparse, "Expected :j_sparse")

# 3c. J_SHEET (min J@20 Dens >= 200 /km2 => all 6 J lenses >= 251,328 inside 20 km)
j_sheet_pops = [0.0, 60.0, 120.0, 180.0, 240.0, 300.0].map.with_index do |az, idx|
  rad = az * Mtaani::Environ::Constants::DEG_TO_RAD
  tag = offset_tag(origin, dx_km: 30.0 * Math.sin(rad), dy_km: 30.0 * Math.cos(rad))
  Mtaani::GeoPop.new(name: "MetroSector#{idx}", geotag: tag, population: 300_000)
end
assert(lex_from_fixture(origin, j_sheet_pops).j_horizon == :j_sheet, "Expected :j_sheet")

# 3d. J_LINEAR (X@20 >= 25 /km2 and opposite axis J0+J3 >= 25 /km2, 4 flanks < 0.25x)
j_linear_pops = [
  Mtaani::GeoPop.new(name: "CorridorCenter", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 1.0),   population: 40_000),
  Mtaani::GeoPop.new(name: "CorridorNorth",  geotag: offset_tag(origin, dx_km: 0.0, dy_km: 30.0),  population: 120_000),
  Mtaani::GeoPop.new(name: "CorridorSouth",  geotag: offset_tag(origin, dx_km: 0.0, dy_km: -30.0), population: 120_000)
]
assert(lex_from_fixture(origin, j_linear_pops).j_horizon == :j_linear, "Expected :j_linear")

# 3e. J_OUTWARD (X Pop@5 == 0, X arrow Wt <= 2, populated J arrow pulling radially away)
# Place major city 48 km North (18 km North of J0 at 30 km, outside X@20 so X arrow is nil / Wt 0)
j_outward_pops = [
  Mtaani::GeoPop.new(name: "DistantMetro", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 48.0), population: 1_500_000)
]
assert(lex_from_fixture(origin, j_outward_pops).j_horizon == :j_outward, "Expected :j_outward")

# 3f. J_EDGE_IN (1-3 empty/light J lenses opposite 3-5 heavy J lenses, X dense inside heavy pull)
j_edge_in_pops = [
  Mtaani::GeoPop.new(name: "CoastalCore", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 1.0), population: 300_000),
  *[0.0, 60.0, 120.0].map.with_index do |az, idx|
    rad = az * Mtaani::Environ::Constants::DEG_TO_RAD
    tag = offset_tag(origin, dx_km: 30.0 * Math.sin(rad), dy_km: 30.0 * Math.cos(rad))
    Mtaani::GeoPop.new(name: "InlandSector#{idx}", geotag: tag, population: 200_000)
  end
]
assert(lex_from_fixture(origin, j_edge_in_pops).j_horizon == :j_edge_in, "Expected :j_edge_in")

# 3g. J_EDGE_OUT (1-3 adjacent heavy J >= 25 /km2 opposite light/empty J, X light/empty)
# Place city 30 km North (inside J0@20, outside X@20; J0 arrow points straight to J0 center => dist 0, bearing 0 deg)
j_edge_out_pops = [
  Mtaani::GeoPop.new(name: "BasinCity", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 30.0), population: 250_000)
]
# Note: at J0 center (dist 0), bearing_deg == 0.0 == J0 azimuth (0.0), which triggers J_OUTWARD first;
# place BasinCity 10 km West of J0 so J0 arrow bearing is 270 deg (90 deg off 0 deg) or 12 km SW (bearing 225 deg > 90 deg off 0 deg)
j_edge_out_sw_pops = [
  Mtaani::GeoPop.new(name: "EscarpmentBasin", geotag: offset_tag(origin, dx_km: -8.0, dy_km: 22.0), population: 250_000)
]
assert(lex_from_fixture(origin, j_edge_out_sw_pops).j_horizon == :j_edge_out, "Expected :j_edge_out")

# 3h. J_CENTRAL (X holds primary local mass; surrounding J lenses < 0.4x X@20 Dens)
j_central_pops = [
  Mtaani::GeoPop.new(name: "IsolatedHub", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 1.0),  population: 400_000),
  Mtaani::GeoPop.new(name: "Satellite",   geotag: offset_tag(origin, dx_km: 0.0, dy_km: 30.0), population: 60_000)
]
assert(lex_from_fixture(origin, j_central_pops).j_horizon == :j_central, "Expected :j_central")
puts "PASS [Phase 3 J-Lexer]: all 8 J_HORIZON tokens and precedence rules verified"

# 4. Invalid input guard
assert_raises(Mtaani::MinorError, "Expected MinorError for non-GeopopRadar input") do
  Mtaani::Classify.lex_radar(Object.new)
end
puts "PASS [Phase 3 Guard]: non-GeopopRadar input rejected with Mtaani::MinorError"
