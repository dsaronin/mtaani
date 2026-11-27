# frozen_string_literal: true

require_relative "../lib/mtaani/location_data"
# ***********************************

module Mtaani
  class FindLocation
# ***********************************

    def locate(location_data)
      raise Mtaani::MinorError, "Expected Mtaani::LocationData" unless location_data.is_a?(LocationData)

      {
        matched: false,
        stub: true,
        cache_key: location_data.cache_key,
        query: location_data.to_h
      }
    end

# ***********************************
  end   # class
end  # module
