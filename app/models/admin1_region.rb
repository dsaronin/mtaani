# frozen_string_literal: true

require_relative "application_record"
require_relative "../../lib/mtaani/environ"

# **************************************
module Mtaani
# **************************************
  # ActiveRecord persistence model mapped to the +admin1_regions+ GeoNames
  # lookup table (primary key: composite +"<country_code>.<admin1_code>"+ +code+).
  #
  # Aspect Model Contract:
  # - {.locate} accepts an anchor {Mtaani::PlaceData} value object and returns
  #   a single-element +Array<Mtaani::GeoPlace>+ on match, or +[]+ when absent.
# **************************************
  class Admin1Region < ApplicationRecord
# **************************************

    self.table_name  = "admin1_regions"
    self.primary_key = "code"

    # Resolves the first-order administrative region aspect for +place_data+
    # as an array of {Mtaani::GeoPlace}.
    #
    # @param place_data [Mtaani::PlaceData, nil] representative spatial match
    # @return [Array<Mtaani::GeoPlace>] single-element array on match, or +[]+
    def self.locate(place_data)
      country = place_data&.country_code.to_s.strip.upcase
      admin1  = place_data&.admin1_code.to_s.strip.upcase
      return [] if country.empty? || admin1.empty?

      record = find_by(country_code: country, admin1_code: admin1)
      record ? [record.to_geo_place] : []
    end

    # Projects this +Admin1Region+ row into an immutable {Mtaani::GeoPlace} value object.
    #
    # @return [Mtaani::GeoPlace]
    def to_geo_place
      GeoPlace.new(name: name, code: code)
    end

# **************************************
  end   # class
end  # module
