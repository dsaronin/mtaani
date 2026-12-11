# frozen_string_literal: true

require_relative "geo_tag"
require_relative "gravity_arrow"

# **************************************
module Mtaani
# **************************************
  # Immutable empirical spot-meter readout for a single GeopopRadar lens
  # (:center for X, or :hex_0..:hex_5 for the six hexagonal J lenses).
# **************************************
  RadarLens = Data.define(
    :id,
    :azimuth_deg,
    :lens_geotag,
    :radii_km,
    :pops,
    :densities,
    :z_capture_ratios,
    :spot_count_5km,
    :arrow,
    :local_arrow
  ) do
    def initialize(
      id:,
      azimuth_deg:,
      lens_geotag:,
      radii_km:,
      pops:,
      densities:,
      z_capture_ratios:,
      spot_count_5km:,
      arrow:,
      local_arrow: nil
    )
      super(
        id:               id,
        azimuth_deg:      azimuth_deg,
        lens_geotag:      lens_geotag,
        radii_km:         radii_km,
        pops:             pops,
        densities:        densities,
        z_capture_ratios: z_capture_ratios,
        spot_count_5km:   spot_count_5km,
        arrow:            arrow,
        local_arrow:      local_arrow
      )
    end
  end

# **************************************
end  # module
