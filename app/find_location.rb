# frozen_string_literal: true

require_relative "../lib/mtaani/error"
require_relative "../lib/mtaani/location_cache"
require_relative "../lib/mtaani/location_data"
require_relative "../lib/mtaani/location_dataset"

# ***********************************
module Mtaani
# ***********************************
  # Core reverse-geocoding orchestration engine.
  #
  # Enforces a pure {Mtaani::LocationData} -> {Mtaani::LocationData} domain
  # boundary: resolves cached {Mtaani::GeoData} via {LocationCache} on hit,
  # delegates misses to {LocationDataset}, caches matched results, and
  # preserves the caller's request attributes (raw coordinates and format).
# ***********************************
  class FindLocation
# ***********************************

    attr_reader :cache, :dataset

    def initialize(cache: LocationCache.new, dataset: LocationDataset.new)
      @cache   = cache
      @dataset = dataset
    end

    # Resolves geographic context for +target+.
    #
    # @param target [Mtaani::LocationData] validated query parameters
    # @return [Mtaani::LocationData] frozen value object with resolved {#geo_data}
    def locate(target)
      cached = @cache.locate_in_cache(target)
      return target.with(geo_data: cached.geo_data) if cached

      found = @dataset.locate_in_dataset(target)
      @cache.add_to_cache(found) if found.geo_data.matched?
      found
    end

# ***********************************
  end   # class
end  # module
