# frozen_string_literal: true

require_relative "environ"
require_relative "geo_tag"
require_relative "error"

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
    :weight,
    :population_class
  ) do
    def initialize(
      name:,
      anchor_geotag:,
      geotag_delta:,
      distance_km:,
      bearing_deg:,
      population:,
      weight:,
      population_class: nil
    )
      unless population_class.nil? || Environ::Constants::POPULATION_CLASSES.include?(population_class)
        raise Mtaani::MinorError, "Invalid GravityArrow population_class: #{population_class.inspect}"
      end

      super(
        name:             name,
        anchor_geotag:    anchor_geotag,
        geotag_delta:     geotag_delta,
        distance_km:      distance_km,
        bearing_deg:      bearing_deg,
        population:       population,
        weight:           weight,
        population_class: population_class
      )
    end
  end

# **************************************
end  # module
