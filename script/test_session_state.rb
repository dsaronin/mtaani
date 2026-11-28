#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/location_data"

Environ      = Mtaani::Environ
SessionState = Mtaani::Environ::SessionState
LocationData = Mtaani::LocationData

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

# 1. Standalone SessionState construction and capacity validation
assert_raises(Mtaani::MajorError, "Rejects invalid cache_capacity") { SessionState.new(cache_capacity: 0) }

standalone = SessionState.new(cache_capacity: 4)
assert(standalone.location_cache.is_a?(Mtaani::LocationCache), "Exposes Mtaani::LocationCache reader")
assert(standalone.location_cache.to_h == { size: 0, hits: 0, misses: 0 }, "Initializes with empty cache")
puts "PASS [standalone]: SessionState initialization & LocationCache delegation"

# 2. Environ singleton integration
env = Environ.instance
assert(env.session_state.is_a?(SessionState), "Environ.instance exposes SessionState")
assert(env.session_state.location_cache.is_a?(Mtaani::LocationCache), "Environ.instance.session_state holds LocationCache")
puts "PASS [environ]: Environ.instance.session_state wired"

# 3. Cache persistence and #clear! reset through Environ.instance.session_state
loc_a = LocationData.new_from_params({ lat: "37.8044", lon: "-122.2712" })
loc_b = LocationData.new_from_params({ lat: "37.8041", lon: "-122.2714" })

cache = env.session_state.location_cache
assert(cache.locate_in_cache(loc_a).nil?, "Initial cache lookup misses")
cache.add_to_cache(loc_a)
hit = cache.locate_in_cache(loc_b)
assert(hit.equal?(loc_a), "Cache persists entry and resolves matching quantized cell")
assert(cache.to_h == { size: 1, hits: 1, misses: 1 }, "Telemetry reflects size=1, hits=1, misses=1")

assert(env.session_state.clear! == true, "SessionState#clear! returns true")
assert(cache.to_h == { size: 0, hits: 0, misses: 0 }, "SessionState#clear! resets cache entries and counters")
puts "PASS [clear!]: SessionState#clear! resets cache state cleanly"
