# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "models/admin1_region"
require_relative "models/admin2_division"
require_relative "models/country"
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

      anchor   = select_anchor(found_place, target.granularity)
      geo_data = GeoData.new(
        nation:   Country.locate(anchor),
        region:   Admin1Region.locate(anchor),
        admins:   Admin2Division.locate(anchor),
        local:    resolve_local(found_place.local, target.target_geotag),
        features: resolve_features(found_place.features, target.target_geotag)
      )

      target.with(geo_data: geo_data)
    end

    private

    # Selects the representative PlaceData record for administrative hierarchy lookup.
    def select_anchor(found_place, granularity)
      if granularity == Environ::Constants::GRANULARITY_MODES[1]
        found_place.features.first || found_place.local
      else
        found_place.local || found_place.features.first
      end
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
