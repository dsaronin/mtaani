# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../lib/mtaani/error"
require_relative "classify"
require_relative "geo_probe"
require_relative "models/place"
require_relative "models/country"
require_relative "models/admin1_region"
require_relative "models/admin2_division"

# **************************************

module Mtaani

# **************************************
# Spatial dataset lookup boundary for the GeoNames SQLite database.
#
# Classifies target coordinates via {Mtaani::Classify.geo_classify} and
# projects resolved administrative hierarchy, local settlement anchor, and
# subtype-weighted geographic features into an immutable {Mtaani::LocationData}.
# **************************************

  class LocationDataset

# **************************************
    NON_FEATURE_CLASSES = [
      Environ::Constants::ADMIN_CLASS,
      Environ::Constants::POPULATED_CLASS
    ].freeze

    attr_reader :db_path, :probe

# **************************************
    def initialize(db_path: nil, probe: nil)
      resolved_path = db_path.to_s.strip
      @db_path      = resolved_path.empty? ? Environ.instance.db_path : resolved_path
      @probe        = probe || Mtaani::GeoProbe.new(db_path: @db_path)
    end

# **************************************
# Resolves geographic context for +target+ from the spatial dataset.
#
# @param target [Mtaani::LocationData] validated query parameters
# @return [Mtaani::LocationData] frozen value object populated with {#geo_data}
# @raise [Mtaani::MinorError] if +target+ is not a {Mtaani::LocationData}
# @raise [Mtaani::MajorError] if the database file is missing or invalid
# **************************************
def locate_in_dataset(target)
      validate_target!(target)

      origin   = target.target_geotag
      solution = Mtaani::Classify.geo_classify(origin, probe: @probe)
      radius   = solution.feature_capture_radius.to_f

      candidates         = fetch_candidates(origin, radius)
      feature_candidates = fetch_feature_candidates(origin, radius)
      geo_data           = build_geo_data(target, solution, candidates, feature_candidates)

      target.with(geo_data: geo_data)
    end

    private

    def validate_target!(target)
      return if target.is_a?(Mtaani::LocationData)

      raise Mtaani::MinorError, "target must be a Mtaani::LocationData (got #{target.class})"
    end

    def fetch_candidates(origin, radius_km)
      Database.with_connection(db_path: @db_path, verify_schema: true) do
        rows = Mtaani::Place.dataset_candidates_in_box(origin.bounding_box(radius_km))
        filter_and_sort_by_distance(rows, origin, radius_km)
      end
    end

    def fetch_feature_candidates(origin, radius_km)
      Database.with_connection(db_path: @db_path, verify_schema: true) do
        rows = Mtaani::Place.feature_candidates_in_box(
          origin.bounding_box(radius_km),
          excluded_classes: NON_FEATURE_CLASSES
        )
        filter_and_sort_by_distance(rows, origin, radius_km)
      end
    end

    def filter_and_sort_by_distance(rows, origin, radius_km)
      rows.each_with_object([]) do |place, acc|
        dist_km = origin.distance_to(place.geotag)
        next if dist_km > radius_km

        acc << { place: place, dist_km: dist_km }
      end.sort_by { |entry| [entry[:dist_km], entry[:place].name] }
    end

    def build_geo_data(target, solution, candidates, feature_candidates)
      nation, region, admins = resolve_administratives(candidates)
      features               = resolve_features(feature_candidates, target.max_features)

      GeoData.new(
        nation:   nation,
        region:   region,
        admins:   admins,
        local:    resolve_local(solution, features),
        features: features
      )
    end

    def resolve_administratives(candidates)
      return [[], [], []] if candidates.empty?

      Database.with_connection(db_path: @db_path, verify_schema: true) do
        primary_place = candidates.first[:place]
        primary_pd    = primary_place.to_place_data

        nation = Mtaani::Country.locate(primary_pd)
        region = Mtaani::Admin1Region.locate(primary_pd)
        admins = Mtaani::Admin2Division.locate(primary_pd)

        if admins.empty?
          admin2_entry = candidates.find do |entry|
            pl = entry[:place]
            pl.country_code == primary_place.country_code &&
              pl.admin1_code == primary_place.admin1_code &&
              !pl.admin2_code.to_s.strip.empty?
          end
          admins = Mtaani::Admin2Division.locate(admin2_entry[:place].to_place_data) if admin2_entry
        end

        [nation, region, admins]
      end
    end

    def resolve_local(solution, features = [])
      LocalResolver.new(solution, features).resolve
    end

    def resolve_features(feature_candidates, max_features)
      return [] if max_features <= 0

      feature_candidates.first(max_features).map do |entry|
        place = entry[:place]
        GeoPlace.new(name: place.name, code: place.item_code, distance: entry[:dist_km])
      end
    end

# **************************************
    # Transient per-query evaluator applying the ordered local-anchor
    # heuristic cascade over a {Mtaani::RadarSolution} and resolved features.
# **************************************
    class LocalResolver
      LOCAL_ARROW_EXCLUDED_POP_CLASSES = Environ::Constants::LOCAL_ARROW_EXCLUDED_POP_CLASSES
      LOCAL_ARROW_GEOM_CLASSES         = Environ::Constants::LOCAL_ARROW_GEOM_CLASSES
      LOCAL_ARROW_RADIUS_KM            = Environ::Constants::LOCAL_ARROW_RADIUS_KM
      LOCAL_FEATURE_POP_CLASSES        = Environ::Constants::LOCAL_FEATURE_POP_CLASSES
      LOCAL_FEATURE_GEOM_CLASSES       = Environ::Constants::LOCAL_FEATURE_GEOM_CLASSES

      def initialize(solution, features = [])
        @solution = solution
        @features = features
      end

      def resolve
        skewed_geometry_local_arrow ||
        remote_terrain_feature ||
        default_gravity_arrow ||
        []
      end

      # Rule 1: Local Arrow priority for skewed geometries
      def skewed_geometry_local_arrow
        return nil if LOCAL_ARROW_EXCLUDED_POP_CLASSES.include?(@solution.population_class)
        return nil unless LOCAL_ARROW_GEOM_CLASSES.include?(@solution.geometry_class)
        return nil if @solution.local_gravity_arrow.nil?
        return nil if @solution.gravity_arrow.nil?
        return nil unless @solution.gravity_arrow.distance_km > LOCAL_ARROW_RADIUS_KM

        arrow_to_places(@solution.local_gravity_arrow)
      end

      private

      # Rule 2: Feature priority for remote terrains
      def remote_terrain_feature
        return nil if @solution.is_urban
        return nil unless LOCAL_FEATURE_POP_CLASSES.include?(@solution.population_class)
        return nil unless LOCAL_FEATURE_GEOM_CLASSES.include?(@solution.geometry_class)
        return nil if @features.empty?

        [@features.first]
      end

      # Rule 3: Gravity Arrow default
      def default_gravity_arrow
        arrow_to_places(@solution.gravity_arrow)
      end

      def arrow_to_places(arrow)
        return nil if arrow.nil?

        [GeoPlace.new(name: arrow.name, distance: arrow.distance_km)]
      end
    end

    private_constant :LocalResolver

# **************************************
  end   # class
end  # module
