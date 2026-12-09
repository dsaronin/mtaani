# frozen_string_literal: true

require_relative "application_record"
require_relative "../../lib/mtaani/environ"

# **************************************
module Mtaani
# **************************************
  # ActiveRecord persistence model mapped to the +places+ GeoNames table
  # (primary key: +geonameid+).
  #
  # Value Object Contract:
  # - {#to_place_data} projects a persisted row into an immutable
  #   {Mtaani::PlaceData} value object. Because +PlaceData+ requires non-nil
  #   +geotag+, +item_name+, +item_code+, and +country_code+ (per the NOT NULL
  #   schema constraints on +places+), callers must only convert persisted or
  #   fully populated +Place+ records.
# **************************************
  class Place < ApplicationRecord
# **************************************

self.table_name  = "places"
    self.primary_key = "geonameid"

    # Returns true when this record represents a populated settlement (+P.*+).
    #
    # @return [Boolean]
    def populated?
      feature_class == Environ::POPULATED_CLASS
    end

    # Constructs an immutable {Mtaani::GeoTag} from this record's WGS84 coordinates.
    #
    # @return [Mtaani::GeoTag]
    def geotag
      GeoTag.new(lat: latitude, lon: longitude)
    end

    # Composite GeoNames feature identifier (e.g., "P.PPL", "H.STM").
    #
    # @return [String]
    def item_code
      "#{feature_class}.#{feature_code}"
    end

    # Projects this +Place+ row into an immutable {Mtaani::PlaceData} value object.
    #
    # @return [Mtaani::PlaceData]
    def to_place_data
      PlaceData.new(
        geotag: geotag,
        item_name: name,
        item_code: item_code,
        country_code: country_code,
        admin1_code: admin1_code,
        admin2_code: admin2_code
      )
    end

# **************************************
  end   # class
end  # module
