#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../db/schema"
require_relative "../app/geo_probe"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

# 1. Verify centralized constants are loaded and frozen
assert(Mtaani::Environ::SETTLEMENT_STRUCTURE_CODES.frozen?, "SETTLEMENT_STRUCTURE_CODES must be frozen")
assert(Mtaani::Environ::SETTLEMENT_STRUCTURE_CODES.include?("OBS"), "SETTLEMENT_STRUCTURE_CODES must include OBS")
assert(Mtaani::Environ::SETTLEMENT_STRUCTURE_CODES.include?("AIRF"), "SETTLEMENT_STRUCTURE_CODES must include AIRF")
assert(!Mtaani::Environ::SETTLEMENT_STRUCTURE_CODES.include?("CMP"), "SETTLEMENT_STRUCTURE_CODES must exclude CMP")
assert(Mtaani::Environ::POPULATION_CLASSES.frozen?, "POPULATION_CLASSES must be frozen")
assert(Mtaani::Environ::GEOMETRY_CLASSES.frozen?, "GEOMETRY_CLASSES must be frozen")
assert(Mtaani::Environ::Z_POP_BOUNDS.frozen?, "Z_POP_BOUNDS must be frozen")
assert(Mtaani::Environ::Z_POP_BOUNDS[:z_city] == (1_000_000...5_000_000), "Z_POP_BOUNDS[:z_city] mismatch")
assert(Mtaani::Environ::GEO_TOKENS.frozen?, "GEO_TOKENS must be frozen")
assert(Mtaani::Environ::GEO_TOKENS.values.all?(&:frozen?), "All GEO_TOKENS arrays must be frozen")
assert(Mtaani::Environ::RADAR_LEXER_THRESHOLDS[:s5_pos_min_count] == 5, "s5_pos_min_count must be 5")
puts "PASS [Phase 1 Constants]: all Classify constants loaded and frozen"

# 2. Verify Data.define value objects
tokens = Mtaani::RadarLexTokens.new(z_tier: :z_metro, j_horizon: :j_edge_out, x_profile: :x_empty)
assert(tokens.frozen? && tokens.z_tier == :z_metro, "RadarLexTokens mismatch")

rule = Mtaani::StateTransitionRule.new(
  from: :start, guards: { z_tier: [:z_null] }, to: :end,
  terminal: true, population_class: :desolate, geometry_class: :desolate,
  is_urban: false, feature_capture_radius: 50
)
assert(rule.frozen? && rule.terminal == true && rule.is_urban == false, "StateTransitionRule mismatch")
assert(rule.population_class == :desolate && rule.geometry_class == :desolate, "StateTransitionRule tuple mismatch")

arrow = Mtaani::GravityArrow.new(
  name: "Oakland", anchor_geotag: Mtaani::GeoTag.new(lat: 37.8, lon: -122.27),
  geotag_delta: { d_lat: 0.0, d_lon: 0.0 }, distance_km: 1.2,
  bearing_deg: 90.0, population: 433_000, weight: 80
)
sol = Mtaani::RadarSolution.new(
  population_class: :metro, geometry_class: :expanse, is_urban: true, feature_capture_radius: 5,
  gravity_arrow: arrow, radar_lex_tokens: tokens, transition_path: %i[start urban_basin basin_expanse end]
)
assert(sol.frozen? && sol.tuple == %i[metro expanse] && sol.gravity_arrow.distance_km == 1.2, "RadarSolution mismatch")
assert(sol.local_gravity_arrow.nil?, "Expected local_gravity_arrow to default to nil")
puts "PASS [Phase 1 Value Objects]: RadarLexTokens, StateTransitionRule, and RadarSolution verified"

# 3. Verify GeoProbe#spot_counts_within filters S.* to SETTLEMENT_STRUCTURE_CODES (excludes S.CMP)
tmp_dir = Dir.mktmpdir("mtaani_phase1_probe_")
db_path = File.join(tmp_dir, "test_probe.sqlite3")

begin
  conn = Mtaani::Database.connect!(db_path: db_path)
  Mtaani::Schema.create_all!(conn)

  # Mount Wilson coordinates with 1 OBS (included) and 2 CMP (excluded)
  conn.execute(<<~SQL)
    INSERT INTO places (geonameid, name, feature_class, feature_code, domain, country_code, population, popularity_count, latitude, longitude)
    VALUES
      (1, 'Mount Wilson Observatory', 'S', 'OBS', 3, 'US', 0, 1, 34.2258, -118.0573),
      (2, 'Devore Campground', 'S', 'CMP', 3, 'US', 0, 1, 34.2433, -118.0359),
      (3, 'Hoegee Campground', 'S', 'CMP', 3, 'US', 0, 1, 34.2078, -118.0334);
  SQL
  conn.execute(<<~SQL)
    INSERT INTO places_rtree (id, min_lat, max_lat, min_lon, max_lon)
    VALUES
      (1, 34.2258, 34.2258, -118.0573, -118.0573),
      (2, 34.2433, 34.2433, -118.0359, -118.0359),
      (3, 34.2078, 34.2078, -118.0334, -118.0334);
  SQL
  Mtaani::Database.disconnect!

  probe  = Mtaani::GeoProbe.new(db_path: db_path)
  target = Mtaani::GeoTag.new_from_raw(34.2243, -118.0570)
  counts = probe.spot_counts_within([target], radius_km: 5.0)

  assert(counts[target] == 1, "Expected 1 filtered S.* structure (OBS only), got #{counts[target]}")
  puts "PASS [Phase 1 GeoProbe]: spot_counts_within filtered S.* to SETTLEMENT_STRUCTURE_CODES (count=1, CMP excluded)"
ensure
  Mtaani::Database.disconnect!
  FileUtils.rm_rf(tmp_dir)
end
