#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../lib/mtaani/location_cache"

LocationCache = Mtaani::LocationCache
LocationData  = Mtaani::LocationData

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

def build_loc(lat, lon, precision: 3)
  LocationData.new_from_params({ lat: lat, lon: lon, precision: precision })
end

# 1. Capacity validation & initial state
assert_raises(Mtaani::MajorError, "Rejects zero capacity") { LocationCache.new(capacity: 0) }
assert_raises(Mtaani::MajorError, "Rejects capacity above range") { LocationCache.new(capacity: 1001) }
assert_raises(Mtaani::MajorError, "Rejects non-integer capacity") { LocationCache.new(capacity: "abc") }

cache = LocationCache.new(capacity: 3)
assert(cache.to_h == { size: 0, hits: 0, misses: 0 }, "Initial status hash is zeroed")
puts "PASS [init]: capacity validation & zeroed initial telemetry"

# 2. Input type guardrails
assert_raises(Mtaani::MinorError, "locate_in_cache rejects non-LocationData") { cache.locate_in_cache("37.804|-122.271") }
assert_raises(Mtaani::MinorError, "add_to_cache rejects non-LocationData") { cache.add_to_cache({ lat: 37.8 }) }
assert_raises(Mtaani::MinorError, "remove_from_cache rejects non-LocationData") { cache.remove_from_cache(nil) }
puts "PASS [guardrails]: rejects non-LocationData arguments with Mtaani::MinorError"

# 3. Misses, adds, and hits
loc1 = build_loc(37.8044, -122.2712)
loc2 = build_loc(38.7744, -120.2961)
loc3 = build_loc(-6.7924, 39.2083)
loc4 = build_loc(41.0082, 28.9784)

assert(cache.locate_in_cache(loc1).nil?, "Initial lookup misses and returns nil")
assert(cache.misses == 1 && cache.hits == 0, "Miss counter increments on miss")

cache.add_to_cache(loc1)
cache.add_to_cache(loc2)
cache.add_to_cache(loc3)
assert(cache.size == 3, "Cache holds 3 entries at capacity")

# Query with a distinct LocationData instance sharing the same quantized cell as loc1
loc1_same_cell = build_loc(37.8041, -122.2714)
hit = cache.locate_in_cache(loc1_same_cell)
assert(hit.equal?(loc1), "Returns original stored LocationData reference on hit")
assert(cache.hits == 1 && cache.misses == 1, "Hit counter increments on match")
puts "PASS [lookup]: miss/add/hit counters & reference preservation verified"

# Verify cached LocationData preserves attached populated GeoData across cell queries
geo_cache = LocationCache.new(capacity: 2)
oakland_geo = Mtaani::GeoData.new(
  nation: [Mtaani::GeoPlace.new(name: "United States", code: "US")],
  region: [Mtaani::GeoPlace.new(name: "California", code: "CA")],
  local:  [Mtaani::GeoPlace.new(name: "Oakland", code: "P.PPLA2", distance: 0.2)]
)
enriched_oakland = loc1.with(geo_data: oakland_geo)
geo_cache.add_to_cache(enriched_oakland)
cached_hit = geo_cache.locate_in_cache(loc1_same_cell)
assert(cached_hit.equal?(enriched_oakland), "Returns enriched LocationData reference on hit")
assert(
  cached_hit.geo_data.to_h == {
    nation:   ["US"],
    region:   ["CA"],
    admins:   [],
    local:    ["Oakland"],
    features: []
  },
  "Cached GeoData preserved intact"
)
puts "PASS [geo_data cache]: populated GeoData preserved on cached LocationData"

# 4. Duplicate key behavior on add_to_cache (no-op, promote MRU, count hit)
cache.add_to_cache(loc1_same_cell)
assert(cache.size == 3, "Duplicate add does not increase cache size")
assert(cache.hits == 2, "Duplicate add increments hits")
assert(cache.locate_in_cache(loc1).equal?(loc1), "Original reference retained after duplicate add")
assert(cache.hits == 3, "Subsequent lookup records hit")
puts "PASS [duplicate]: duplicate add is no-op, promotes MRU, and increments hits"

# 5. LRU eviction (loc1 was promoted to MRU, so loc2 is now the oldest/LRU entry)
cache.add_to_cache(loc4)
assert(cache.size == 3, "Size remains capped at 3 after eviction")
assert(cache.locate_in_cache(loc2).nil?, "Least-recently-used entry (loc2) was evicted")
assert(!cache.locate_in_cache(loc1).nil?, "Promoted entry (loc1) was retained")
assert(!cache.locate_in_cache(loc3).nil?, "Entry loc3 was retained")
assert(!cache.locate_in_cache(loc4).nil?, "Newest entry (loc4) was retained")
puts "PASS [eviction]: LRU entry evicted while promoted MRU entry retained"

# 6. Removal and telemetry formatting
assert(cache.remove_from_cache(loc3) == true, "remove_from_cache returns true when entry removed")
assert(cache.remove_from_cache(loc3) == false, "remove_from_cache returns false when absent")
assert(cache.size == 2, "Size decrements after removal")

status_text = cache.to_s
assert(status_text.include?("MTAANI Location Cache"), "to_s includes canonical header")
assert(status_text.include?("size:"), "to_s includes size")
assert(status_text.include?("hits:"), "to_s includes hits")
assert(status_text.include?("misses:"), "to_s includes misses")
assert(!status_text.include?("capacity"), "to_s omits capacity")
puts "PASS [telemetry]: removal & #to_s / #to_h formatting verified"
puts status_text

# 7. Full reset via clear_cache
cache.clear_cache
assert(cache.to_h == { size: 0, hits: 0, misses: 0 }, "clear_cache resets size, hits, and misses")
puts "PASS [clear_cache]: entries and counters reset to zero"

# 8. Thread-safety smoke test
concurrent_cache = LocationCache.new(capacity: 5)
samples = (1..10).map { |i| build_loc(37.0 + i * 0.01, -122.0 - i * 0.01) }
threads = 8.times.map do
  Thread.new do
    50.times do
      item = samples.sample
      concurrent_cache.add_to_cache(item)
      concurrent_cache.locate_in_cache(item)
    end
  end
end
threads.each(&:join)
status = concurrent_cache.to_h
assert(status[:size] <= 5, "Concurrent access preserves capacity bound")
assert(status[:hits] + status[:misses] >= 400, "Concurrent access accounts for all lookups and duplicate-add hits")
puts "PASS [concurrency]: 8 threads x 50 iterations maintained capacity & telemetry (#{status})"
