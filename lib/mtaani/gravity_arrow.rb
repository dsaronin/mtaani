# frozen_string_literal: true

require_relative "geo_tag"

# **************************************
module Mtaani
# **************************************
  # Immutable directional vector from a lens center ({Mtaani::GeoTag}) toward
  # the dominant population anchor inside that lens's 20 km disk.
# **************************************
  GravityArrow = Data.define(
    :name,
    :anchor_geotag,
    :geotag_delta,
    :distance_km,
    :bearing_deg,
    :population,
    :weight
  )

# **************************************
end  # module
