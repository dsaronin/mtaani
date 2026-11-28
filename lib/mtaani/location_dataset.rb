# frozen_string_literal: true

require_relative "error"
require_relative "location_data"

# **************************************
module Mtaani
# **************************************
  # Skeletal spatial query boundary for the GeoNames SQLite database.
  #
  # Accepts a validated {Mtaani::LocationData} query and returns a
  # {Mtaani::LocationData} value object (carrying {Mtaani::GeoData.empty}
  # until SQLite spatial resolution is implemented in Phase 8).
# **************************************
  class LocationDataset
# **************************************

    attr_reader :db_path

    def initialize(db_path: nil)
      @db_path = db_path
    end

    # Queries the dataset for the given +target+ spatial cell.
    #
    # @param target [Mtaani::LocationData] validated query parameters
    # @return [Mtaani::LocationData] resolved value object (no-op in Phase 7)
    # @raise [Mtaani::MinorError] if +target+ is not a {Mtaani::LocationData}
    def locate_in_dataset(target)
      raise Mtaani::MinorError, "Expected Mtaani::LocationData, got #{target.class}" unless target.is_a?(LocationData)

      target
    end

# **************************************
  end   # class
end  # module
