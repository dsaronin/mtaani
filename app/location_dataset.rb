# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "models/place"

# **************************************
module Mtaani
# **************************************
  # Spatial dataset lookup boundary for the GeoNames SQLite database.
  #
  # Coordinates {Mtaani::Place.locate} to retrieve proximity-filtered
  # local settlements and geographic features, hydrates administrative
  # hierarchy and distance-annotated {Mtaani::GeoPlace} entries across
  # all five {Mtaani::GeoData} slots, and returns an updated
  # {Mtaani::LocationData} value object.
# **************************************
  class LocationDataset
# **************************************

    attr_reader :db_path

    def initialize(db_path: nil)
      @db_path = db_path
    end

    # Resolves geographic context for +target+ from the spatial dataset.
    #
    # @param target [Mtaani::LocationData] validated query parameters
    # @return [Mtaani::LocationData] value object populated with resolved {#geo_data}
    def locate_in_dataset(target)
      found_place = Place.locate(target)
      return target.with(geo_data: GeoData.empty) if found_place.empty?

      anchor   = found_place.local || found_place.features.first
      geo_data = GeoData.new(
        nation:   resolve_nation(anchor),
        region:   resolve_region(anchor),
        admins:   resolve_admins(anchor),
        local:    resolve_local(found_place.local, target.target_geotag),
        features: resolve_features(found_place.features, target.target_geotag)
      )

      target.with(geo_data: geo_data)
    end

    private

    # Stub: resolves country name/code via Country aspect model.
    def resolve_nation(_anchor)
      []
    end

    # Stub: resolves first-order admin region via Admin1Region aspect model.
    def resolve_region(_anchor)
      []
    end

    # Stub: resolves second-order admin division via Admin2Division aspect model.
    def resolve_admins(_anchor)
      []
    end

    # Projects the matched local settlement into a single-element GeoPlace list.
    def resolve_local(local_place, target_geotag)
      return [] if local_place.nil?

      [build_geo_place(local_place, target_geotag)]
    end

    # Projects matched geographic features into distance-annotated GeoPlace entries.
    def resolve_features(feature_places, target_geotag)
      feature_places.map { |fp| build_geo_place(fp, target_geotag) }
    end

    # Converts a PlaceData value object into a distance-annotated GeoPlace.
    def build_geo_place(place_data, target_geotag)
      GeoPlace.new(
        name:     place_data.item_name,
        code:     place_data.item_code,
        distance: place_data.geotag.distance_to(target_geotag)
      )
    end

# **************************************
  end   # class
end  # module
