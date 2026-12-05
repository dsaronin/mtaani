# frozen_string_literal: true

require_relative "geo_tag"

# **************************************
module Mtaani
# **************************************
  # Immutable value object binding a deduplicated settlement or administrative
  # centroid coordinate ({Mtaani::GeoTag}) to its non-negative integer
  # population count.
# **************************************
  GeoPop = Data.define(:geotag, :population)

# **************************************
end  # module
