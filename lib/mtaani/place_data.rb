# frozen_string_literal: true

require_relative "environ"
require_relative "geo_tag"

# **************************************
module Mtaani
# **************************************
  # Immutable value object representing a single matched GeoNames place or
  # geographic feature record retrieved from the spatial dataset.
  #
  # Fields:
  # - +geotag+       [Mtaani::GeoTag] dataset coordinates of the matched record
  # - +item_name+    [String] primary GeoNames place or feature name
  # - +item_code+    [String] composite GeoNames feature code (e.g., "P.PPL", "H.STM")
  # - +country_code+ [String] ISO-3166 alpha-2 country code (e.g., "US", "TZ")
  # - +admin1_code+  [String, nil] first-order administrative division code
  # - +admin2_code+  [String, nil] second-order administrative division code
# **************************************
  PlaceData = Data.define(
    :geotag,
    :item_name,
    :item_code,
    :country_code,
    :admin1_code,
    :admin2_code
  ) do
    def initialize(
      geotag:,
      item_name:,
      item_code:,
      country_code:,
      admin1_code: nil,
      admin2_code: nil
    )
      super(
        geotag: geotag,
        item_name: item_name,
        item_code: item_code,
        country_code: country_code,
        admin1_code: admin1_code,
        admin2_code: admin2_code
      )
    end

    def to_h
      {
        geotag: geotag.to_h,
        item_name: item_name,
        item_code: item_code,
        country_code: country_code,
        admin1_code: admin1_code,
        admin2_code: admin2_code
      }
    end

    def to_s
      admin_path = [country_code, admin1_code, admin2_code].compact.join(".")
      "#{item_name} [#{item_code}] (#{admin_path}) @ #{geotag}"
    end
  end   # Data define

# **************************************
end  # module
