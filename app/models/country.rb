# frozen_string_literal: true

require_relative "application_record"
require_relative "../../lib/mtaani/environ"

# **************************************
module Mtaani
# **************************************
  # ActiveRecord persistence model mapped to the +countries+ GeoNames lookup
  # table (primary key: ISO-3166 alpha-2 +code+).
  #
  # Aspect Model Contract:
  # - {.locate} accepts an anchor {Mtaani::PlaceData} value object and returns
  #   a single-element +Array<Mtaani::GeoPlace>+ on match, or +[]+ when absent.
# **************************************
  class Country < ApplicationRecord
# **************************************

    self.table_name  = "countries"
    self.primary_key = "code"

    # Resolves the nation aspect for +place_data+ as an array of {Mtaani::GeoPlace}.
    #
    # @param place_data [Mtaani::PlaceData, nil] representative spatial match
    # @return [Array<Mtaani::GeoPlace>] single-element array on match, or +[]+
    def self.locate(place_data)
      code = place_data&.country_code.to_s.strip.upcase
      return [] if code.empty?

      record = find_by(code: code)
      record ? [record.to_geo_place] : []
    end

    # Projects this +Country+ row into an immutable {Mtaani::GeoPlace} value object.
    #
    # @return [Mtaani::GeoPlace]
    def to_geo_place
      GeoPlace.new(name: name, code: code)
    end

# **************************************
  end   # class
end  # module
