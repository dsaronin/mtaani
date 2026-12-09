# frozen_string_literal: true

require_relative "../lib/mtaani/environ"

# **************************************
module Mtaani
# **************************************
  # Spatial dataset lookup boundary for the GeoNames SQLite database.
  #
  # Stubbed baseline returning deterministic administrative dummy entries
  # until GeopopRadar / Classify heuristics are wired into {#locate_in_dataset}.
# **************************************
  class LocationDataset
# **************************************

    attr_reader :db_path

    def initialize(db_path: nil)
      @db_path = db_path
    end

    # Resolves geographic context for +target+ from the spatial dataset.
    #
    # @param target [Mtaani::LocationData] validated query parameters
    # @return [Mtaani::LocationData] value object populated with stubbed {#geo_data}
    def locate_in_dataset(target)
      geo_data = GeoData.new(
        nation:   [GeoPlace.new(name: "United States", code: "US")],
        region:   [GeoPlace.new(name: "California", code: "CA")],
        admins:   [GeoPlace.new(name: "Alameda County", code: "001")],
        local:    [],
        features: []
      )

      target.with(geo_data: geo_data)
    end

# **************************************
  end   # class
end  # module
