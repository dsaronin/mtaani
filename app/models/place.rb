# frozen_string_literal: true

require_relative "application_record"
require_relative "../../lib/mtaani/environ"

# **************************************
module Mtaani
# **************************************
  # ActiveRecord persistence model mapped to the +places+ GeoNames table
  # (primary key: +geonameid+).
  #
  # Value Object Contract:
  # - {#to_place_data} projects a persisted row into an immutable
  #   {Mtaani::PlaceData} value object. Because +PlaceData+ requires non-nil
  #   +geotag+, +item_name+, +item_code+, and +country_code+ (per the NOT NULL
  #   schema constraints on +places+), callers must only convert persisted or
  #   fully populated +Place+ records.
# **************************************
  class Place < ApplicationRecord
# **************************************

    self.table_name  = "places"
    self.primary_key = "geonameid"

    # Resolves the nearest populated settlement and top nearby features
    # within +target+'s configured search radii.
    #
    # @param target [Mtaani::LocationData] validated query parameters
    # @return [Mtaani::FoundPlace] matched place/features or {Mtaani::FoundPlace.empty}
    def self.locate(target)
      my_place = FoundPlace.empty
      results  = db_search(target)

      unless results.empty?
        place    = choose_place_by_proximity(results, target)
        features = choose_features_by_proximity(results, target)
        my_place = FoundPlace.new(local: place, features: features) unless place.nil? && features.empty?
      end

      my_place
    end

    # Queries the +places_rtree+ spatial index and +places+ metadata filters
    # to gather candidate records within +target+'s maximum search radius.
    #
    # @param target [Mtaani::LocationData] validated query parameters
    # @return [Array<Mtaani::Place>] candidate records (empty array if none match)
    def self.db_search(target)
      search_radius = [target.local_radius_km, target.feature_radius_km].max
      bounds        = target.target_geotag.bounding_box(search_radius)

      scope = joins("INNER JOIN places_rtree ON places.geonameid = places_rtree.id")
              .where(
                "places_rtree.max_lat >= :min_lat AND places_rtree.min_lat <= :max_lat " \
                "AND places_rtree.max_lon >= :min_lon AND places_rtree.min_lon <= :max_lon",
                bounds
              )
              .where("places.noise_tier >= ?", target.noise_filter)

     unless target.include_pplx
        scope = scope.where.not(
          feature_class: Environ::POPULATED_CLASS,
          feature_code: Environ::PPLX_CODE
        )
      end

      scope.to_a
    end

    # Selects the nearest populated settlement (+P.*+) within +target.local_radius_km+.
    # Ties are broken by higher +priority_weight+, higher +population+, and lower +geonameid+.
    #
    # @param results [Array<Mtaani::Place>] candidate records from {.db_search}
    # @param target [Mtaani::LocationData] validated query parameters
    # @return [Mtaani::PlaceData, nil] top populated place, or nil if none within radius
    def self.choose_place_by_proximity(results, target)
      populated = results.select(&:populated?)
      return nil if populated.empty?

      within_radius = with_distances(populated, target.target_geotag)
                      .select { |_place, dist| dist <= target.local_radius_km }
      return nil if within_radius.empty?

      best_place, _dist = within_radius.min_by do |place, dist|
        [dist, -place.priority_weight, -place.population, place.geonameid]
      end

      best_place.to_place_data
    end

    # Selects top non-populated geographic features (+feature_class != "P"+)
    # within +target.feature_radius_km+, ranked by priority weight and proximity.
    #
    # @param results [Array<Mtaani::Place>] candidate records from {.db_search}
    # @param target [Mtaani::LocationData] validated query parameters
    # @return [Array<Mtaani::PlaceData>] ranked feature value objects (up to +target.max_features+)
    def self.choose_features_by_proximity(results, target)
      return [] if target.max_features <= 0

      non_populated = results.reject(&:populated?)
      return [] if non_populated.empty?

      within_radius = with_distances(non_populated, target.target_geotag)
                      .select { |_place, dist| dist <= target.feature_radius_km }
      return [] if within_radius.empty?

      ranked = within_radius.sort_by do |place, dist|
        [-place.priority_weight, dist, -place.population, place.geonameid]
      end

      ranked.first(target.max_features).map { |place, _dist| place.to_place_data }
    end

    # Returns true when this record represents a populated settlement (+P.*+).
    #
    # @return [Boolean]
    def populated?
      feature_class == Environ::POPULATED_CLASS
    end

    # Constructs an immutable {Mtaani::GeoTag} from this record's WGS84 coordinates.
    #
    # @return [Mtaani::GeoTag]
    def geotag
      GeoTag.new(lat: latitude, lon: longitude)
    end

    # Composite GeoNames feature identifier (e.g., "P.PPL", "H.STM").
    #
    # @return [String]
    def item_code
      "#{feature_class}.#{feature_code}"
    end

    # Projects this +Place+ row into an immutable {Mtaani::PlaceData} value object.
    #
    # @return [Mtaani::PlaceData]
    def to_place_data
      PlaceData.new(
        geotag: geotag,
        item_name: name,
        item_code: item_code,
        country_code: country_code,
        admin1_code: admin1_code,
        admin2_code: admin2_code
      )
    end

    private_class_method def self.with_distances(places, target_geotag)
      places.map { |place| [place, place.geotag.distance_to(target_geotag)] }
    end

# **************************************
  end   # class
end  # module
