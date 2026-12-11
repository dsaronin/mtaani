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

origin = Mtaani::GeoTag.new_from_raw(37.8044, -122.2712)

# 1. Urban coastal metro regime (is_urban: true => attaches center_lens.arrow)
coastal_metro_pops = [
  Mtaani::GeoPop.new(name: "Bayfront Core", geotag: offset_tag(origin, dx_km: 0.0, dy_km: 1.0), population: 450_000),
  *[0.0, 60.0, 120.0].map.with_index do |az, idx|
    rad = az * Mtaani::Environ::Constants::DEG_TO_RAD
    tag = offset_tag(origin, dx_km: 30.0 * Math.sin(rad), dy_km: 30.0 * Math.cos(rad))
    Mtaani::GeoPop.new(name: "MetroSector#{idx}", geotag: tag, population: 1_800_000)
  end
]
urban_probe = FixtureProbe.new(coastal_metro_pops)
urban_sol   = Mtaani::Classify.geo_classify(origin, probe: urban_probe)

assert(urban_sol.is_a?(Mtaani::RadarSolution) && urban_sol.frozen?, "Expected frozen RadarSolution")
assert(urban_sol.population_class == :metro && urban_sol.geometry_class == :coastal, "Expected (:metro, :coastal), got #{urban_sol.tuple.inspect}")
assert(urban_sol.tuple == %i[metro coastal], "Unexpected tuple #{urban_sol.tuple.inspect}")
assert(urban_sol.is_urban == true, "Expected is_urban == true")
assert(urban_sol.feature_capture_radius == 5, "Expected radius 5, got #{urban_sol.feature_capture_radius}")
assert(urban_sol.gravity_arrow.is_a?(Mtaani::GravityArrow), "Expected GravityArrow when is_urban == true")
assert(urban_sol.gravity_arrow.name == "Bayfront Core", "Unexpected arrow anchor: #{urban_sol.gravity_arrow.name}")
assert(urban_sol.gravity_arrow.population_class == :town, "Expected arrow population_class :town, got #{urban_sol.gravity_arrow.population_class}")
assert(urban_sol.local_gravity_arrow.is_a?(Mtaani::GravityArrow), "Expected enriched local_gravity_arrow when within 5 km")
assert(urban_sol.local_gravity_arrow.name == "Bayfront Core", "Unexpected local arrow anchor: #{urban_sol.local_gravity_arrow.name}")
assert(urban_sol.local_gravity_arrow.population_class == :town, "Expected local arrow population_class :town, got #{urban_sol.local_gravity_arrow.population_class}")
assert(urban_sol.transition_path == %i[start urban_basin confined_core end], "Unexpected path: #{urban_sol.transition_path.inspect}")

# Verify passing precomputed GeopopRadar yields identical RadarSolution
precomputed_radar = Mtaani::GeopopRadar.new(origin, probe: urban_probe)
assert(Mtaani::Classify.geo_classify(precomputed_radar) == urban_sol, "Expected identical solution from GeoTag and GeopopRadar")
puts "PASS [Phase 4 Urban Regime]: (:metro, :coastal) classified with is_urban=true, radius=5, and GravityArrow attached"

# 2. Non-urban escarpment wall regime (is_urban: false => center_lens.arrow still attached when present)
escarpment_pops = [
  Mtaani::GeoPop.new(name: "Ridge Hamlet",     geotag: offset_tag(origin, dx_km: 0.0, dy_km: 1.5),   population: 500),
  Mtaani::GeoPop.new(name: "Basin Metropolis", geotag: offset_tag(origin, dx_km: -18.0, dy_km: -14.0), population: 5_500_000)
]
escarpment_sol = Mtaani::Classify.geo_classify(origin, probe: FixtureProbe.new(escarpment_pops))

assert(escarpment_sol.tuple == %i[rural wall], "Expected (:rural, :wall), got #{escarpment_sol.tuple.inspect}")
assert(escarpment_sol.is_urban == false, "Expected is_urban == false")
assert(escarpment_sol.feature_capture_radius == 20, "Expected radius 20, got #{escarpment_sol.feature_capture_radius}")
assert(escarpment_sol.gravity_arrow.is_a?(Mtaani::GravityArrow), "Expected center_lens.arrow attached even when is_urban == false")
assert(escarpment_sol.gravity_arrow.name == "Ridge Hamlet", "Unexpected arrow anchor: #{escarpment_sol.gravity_arrow.name}")
assert(escarpment_sol.gravity_arrow.population_class == :rural, "Expected arrow population_class :rural, got #{escarpment_sol.gravity_arrow.population_class}")
assert(escarpment_sol.local_gravity_arrow&.name == "Ridge Hamlet", "Expected local_gravity_arrow anchored to Ridge Hamlet")
assert(escarpment_sol.local_gravity_arrow.population_class == :rural, "Expected local arrow population_class :rural")
assert(escarpment_sol.transition_path == %i[start urban_basin end], "Unexpected path: #{escarpment_sol.transition_path.inspect}")
puts "PASS [Phase 4 Non-Urban Regime]: (:rural, :wall) classified with is_urban=false, radius=20, and center GravityArrow retained"

# 3. Desolate open-ocean regime (Z_NULL -> (:desolate, :desolate), arrow nil when no places exist)
desolate_sol = Mtaani::Classify.geo_classify(origin, probe: FixtureProbe.new([]))
assert(desolate_sol.tuple == %i[desolate desolate], "Expected (:desolate, :desolate), got #{desolate_sol.tuple.inspect}")
assert(desolate_sol.is_urban == false && desolate_sol.feature_capture_radius == 50, "Unexpected desolate attributes")
assert(desolate_sol.gravity_arrow.nil?, "Expected nil gravity_arrow when no places exist within 20 km")
assert(desolate_sol.local_gravity_arrow.nil?, "Expected nil local_gravity_arrow when no places exist within 5 km")
assert(desolate_sol.transition_path == %i[start end], "Unexpected path: #{desolate_sol.transition_path.inspect}")
puts "PASS [Phase 4 Desolate Regime]: (:desolate, :desolate) classified with is_urban=false, radius=50, and gravity_arrow=nil"

# 4. Invalid input guard
assert_raises(Mtaani::MinorError, "Expected MinorError for invalid target type") do
  Mtaani::Classify.geo_classify("37.8044,-122.2712")
end
puts "PASS [Phase 4 Guard]: invalid target rejected with Mtaani::MinorError"

# 5. Live database benchmark verification (when data/geonames.sqlite3 is present)
if Mtaani::Environ.instance.db_exists?
  probe = Mtaani::GeoProbe.new
  benchmarks = [
    ["369 Palm Oakland CA",  37.8104, -122.2564, %i[metro core]],
    ["Mikocheni B, Dar TZ",  -6.7686,   39.2536, %i[metro coastal]],
    ["San Leandro, CA",      37.7249, -122.1561, %i[city expanse]],
    ["Mount Wilson, CA",     34.2243, -118.0570, %i[remote wall]],
    ["Irente Viewpoint, TZ", -4.7917,   38.2817, %i[village fringe]],
    ["Lushoto, TZ",          -4.7833,   38.2833, %i[village core]],
    ["Orinda, CA",           37.8771, -122.1797, %i[village corridor]],
    ["Pollock Pines, CA",    38.7613, -120.5866, %i[rural corridor]],
    ["Altamont Pass, CA",    37.7438, -121.6533, %i[remote saddle]],
    ["Avalon Catalina, CA",  33.3428, -118.3282, %i[rural island]],
    ["Twin Lakes, CA",       38.1519, -119.3447, %i[remote wilderness]],
    ["Sand Flat CG, CA",     38.7630, -120.3272, %i[rural wilderness]]
  ]

  puts "\nLive DB Benchmark Classifications:"
  benchmarks.each do |label, lat, lon, expected_tuple|
    sol = Mtaani::Classify.geo_classify(Mtaani::GeoTag.new_from_raw(lat, lon), probe: probe)
    assert(sol.tuple == expected_tuple, "#{label}: expected #{expected_tuple.inspect}, got #{sol.tuple.inspect}")
    arrow_label = sol.gravity_arrow ? "#{sol.gravity_arrow.name} (#{format('%.1f', sol.gravity_arrow.distance_km)} km, #{format('%.0f', sol.gravity_arrow.bearing_deg)} deg)" : "nil"
    puts format(
      "  %-22s | %-22s | urban=%-5s | r=%2d km | (%s, %s, %s) | arrow=%s",
      label,
      "(#{sol.population_class}, #{sol.geometry_class})",
      sol.is_urban,
      sol.feature_capture_radius,
      sol.radar_lex_tokens.z_tier,
      sol.radar_lex_tokens.j_horizon,
      sol.radar_lex_tokens.x_profile,
      arrow_label
    )
  end
  puts "PASS [Phase 4 Live DB]: all #{benchmarks.size} benchmark tuples verified"
end
