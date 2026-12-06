# frozen_string_literal: true

require_relative "geo_tag"

# **************************************
module Mtaani
# **************************************
  # Immutable value object binding a GeoNames place name and coordinate
  # ({Mtaani::GeoTag}) to its non-negative integer population count.
# **************************************
  GeoPop = Data.define(:name, :geotag, :population)

# **************************************
end  # module
