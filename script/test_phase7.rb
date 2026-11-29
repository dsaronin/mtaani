#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require_relative "../config/boot"
require_relative "../app/find_location"

FindLocation    = Mtaani::FindLocation
LocationCache   = Mtaani::LocationCache
LocationData    = Mtaani::LocationData
LocationDataset = Mtaani::LocationDataset
GeoData         = Mtaani::GeoData
GeoTag          = Mtaani::GeoTag

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

# Lightweight injectable dataset double for testing FindLocation cache/dataset orchestration
class StubDataset
  attr_reader :calls

  def initialize(responses = {})
    @responses = responses
    @calls     = 0
  end

  def locate_in_dataset(target)
    @calls += 1
    geo = @responses[target.cache_key]
    geo ? target.with(geo_data: geo) : target
  end
end

# 1. Skeletal LocationDataset no-op and guardrail
noop_dataset = LocationDataset.new
query_loc    = LocationData.new_from_params({ lat: "38.7741", lon: "-120.2961" })
noop_result  = noop_dataset.locate_in_dataset(query_loc)

assert(noop_result.equal?(query_loc), "LocationDataset no-op returns target unchanged")
assert(noop_result.geo_data.empty?, "LocationDataset no-op leaves geo_data empty")
assert_raises(Mtaani::MinorError, "LocationDataset rejects non-LocationData") { noop_dataset.locate_in_dataset("invalid") }
puts "PASS [LocationDataset]: skeletal no-op and input guardrail verified"

# 2. Unmatched lookup: cache miss -> dataset miss -> not cached
engine = FindLocation.new
unmatched_res = engine.locate(query_loc)
assert(unmatched_res.is_a?(LocationData), "FindLocation#locate returns LocationData")
assert(unmatched_res.geo_data.empty?, "Unmatched lookup returns empty GeoData")
assert(engine.cache.size == 0 && engine.cache.misses == 1, "Unmatched lookup is not cached")
puts "PASS [unmatched]: cache miss -> no-op dataset -> empty GeoData not cached"

# 4. Matched lookup: cache miss -> dataset hit -> cached -> subsequent cache hit preserves caller attrs
GeoPlace = Mtaani::GeoPlace
kyburz_geo = GeoData.new(
  nation: [GeoPlace.new(name: "United States", code: "US")],
  region: [GeoPlace.new(name: "California", code: "CA")],
  local:  [GeoPlace.new(name: "Kyburz", code: "P.PPL", distance: 0.42)]
)
stub_ds      = StubDataset.new({ "38.774|-120.296" => kyburz_geo })
test_cache   = LocationCache.new(capacity: 5)
wired_engine = FindLocation.new(cache: test_cache, dataset: stub_ds)

first_req  = LocationData.new_from_params({ lat: "38.774111", lon: "-120.296111", format: "short" })
first_res  = wired_engine.locate(first_req)

assert(first_res.is_a?(LocationData) && first_res.frozen?, "First locate returns frozen LocationData")
assert(first_res.geo_data.matched?, "First locate attaches matched GeoData")
assert(stub_ds.calls == 1, "Dataset queried once on cache miss")
assert(test_cache.size == 1 && test_cache.misses == 1 && test_cache.hits == 0, "Matched result stored in cache")

# Second request in same spatial cell with different raw coordinates and :long format
second_req = LocationData.new_from_params({ lat: "38.774499", lon: "-120.296499", format: "long" })
second_res = wired_engine.locate(second_req)

assert(stub_ds.calls == 1, "Dataset NOT queried on cache hit")
assert(test_cache.hits == 1, "Cache hit counter incremented")
assert(second_res.raw_geotag == GeoTag.new(lat: 38.774499, lon: -120.296499), "Caller raw_geotag preserved on cache hit")
assert(second_res.target_geotag == GeoTag.new(lat: 38.774, lon: -120.296), "Caller target_geotag preserved on cache hit")
assert(second_res.format == :long, "Caller format preserved on cache hit")
assert(
  second_res.geo_data.to_h(format: second_res.format) == {
    nation:   ["United States"],
    region:   ["California"],
    admins:   [],
    local:    ["Kyburz"],
    features: []
  },
  "Cached GeoData rendered with caller's :long format"
)
puts "PASS [cache hit]: dataset bypassed and caller raw_geotag/target_geotag/format preserved"

# 5. Live HTTP GET /locate across all four format modes (:short, :long, :full, :debug)
env  = Mtaani::Environ.instance
base = "http://#{env.host}:#{env.port}"

%w[short long full debug].each do |fmt|
  uri = URI("#{base}/locate?lat=37.8044&lon=-122.2712&format=#{fmt}")
  res = Net::HTTP.get_response(uri)
  assert(res.code.to_i == 200, "GET /locate format=#{fmt} returns 200")
  body = JSON.parse(res.body)
  assert(body["matched"] == false, "GET /locate format=#{fmt} reports matched=false")
  assert(body["format"] == fmt, "GET /locate format=#{fmt} echoes format")
  assert(body["location"].is_a?(Hash), "GET /locate format=#{fmt} includes location payload")
end
puts "PASS [HTTP /locate]: verified :short, :long, :full, and :debug responses"
