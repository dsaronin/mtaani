# frozen_string_literal: true
# **************************************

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

# **************************************
# Base R*Tree bounding-box relation joining +places+ to +places_rtree+.
#
# @param bbox [Hash{Symbol => Float}] +:min_lat+, +:max_lat+, +:min_lon+, +:max_lon+
# @return [ActiveRecord::Relation]
# **************************************
    def self.within_bounding_box(bbox)
      joins("INNER JOIN places_rtree ON places.geonameid = places_rtree.id")
        .where(
          "places_rtree.min_lat <= :max_lat AND places_rtree.max_lat >= :min_lat " \
          "AND places_rtree.min_lon <= :max_lon AND places_rtree.max_lon >= :min_lon",
          bbox
        )
    end

# **************************************
# Queries +places_rtree+ and +places+ within +bbox+ for populated +P.PPL*+
# and +A.ADM3+ records (+population > 0+).
#
# @param bbox [Hash{Symbol => Float}] bounding box coordinates
# @return [Array<Mtaani::Place>]
# **************************************
    def self.populated_in_box(bbox)
      within_bounding_box(bbox)
        .where("places.population > 0")
        .where(
          "(places.feature_class = :p_class AND places.feature_code LIKE :ppl_prefix) " \
          "OR (places.feature_class = :a_class AND places.feature_code = :adm3_code)",
          p_class:    Environ::POPULATED_CLASS,
          ppl_prefix: Environ::POP_SETTLEMENT_PREFIX,
          a_class:    Environ::ADMIN_CLASS,
          adm3_code:  Environ::POP_ADMIN_CODE
        )
        .select(:name, :feature_class, :population, :latitude, :longitude)
        .to_a
    end

# **************************************
# Queries +places_rtree+ and +places+ within +bbox+ for all +P.PPL*+ and
# +A.ADM3+ records regardless of population count (including +population = 0+).
#
# @param bbox [Hash{Symbol => Float}] bounding box coordinates
# @return [Array<Mtaani::Place>]
# **************************************
    def self.settlements_in_box(bbox)
      within_bounding_box(bbox)
        .where(
          "(places.feature_class = :p_class AND places.feature_code LIKE :ppl_prefix) " \
          "OR (places.feature_class = :a_class AND places.feature_code = :adm3_code)",
          p_class:    Environ::POPULATED_CLASS,
          ppl_prefix: Environ::POP_SETTLEMENT_PREFIX,
          a_class:    Environ::ADMIN_CLASS,
          adm3_code:  Environ::POP_ADMIN_CODE
        )
        .select(:name, :feature_class, :population, :latitude, :longitude)
        .to_a
    end

# **************************************
# Queries +places_rtree+ and +places+ within +bbox+ for +feature_class = 'S'+
# records matching +Environ::SETTLEMENT_STRUCTURE_CODES+.
#
# @param bbox [Hash{Symbol => Float}] bounding box coordinates
# @return [Array<Mtaani::Place>]
# **************************************
    def self.settlement_spots_in_box(bbox)
      within_bounding_box(bbox)
        .where(
          feature_class: Environ::SPOT_CLASS,
          feature_code:  Environ::SETTLEMENT_STRUCTURE_CODES
        )
        .select(:latitude, :longitude)
        .to_a
    end

# **************************************
# Queries +places_rtree+, +places+, +admin1_regions+, and +admin2_divisions+
# within +bbox+ for non-stream records.
#
# @param bbox [Hash{Symbol => Float}] bounding box coordinates
# @return [Array<Mtaani::Place>] records annotated with +admin1_name+ and +admin2_name+
# **************************************
    def self.non_stream_candidates_in_box(bbox)
      within_bounding_box(bbox)
        .joins(
          "LEFT JOIN admin1_regions ON admin1_regions.country_code = places.country_code " \
          "AND admin1_regions.admin1_code = places.admin1_code"
        )
        .joins(
          "LEFT JOIN admin2_divisions ON admin2_divisions.country_code = places.country_code " \
          "AND admin2_divisions.admin1_code = places.admin1_code " \
          "AND admin2_divisions.admin2_code = places.admin2_code"
        )
        .where(
          "NOT (places.feature_class = ? AND places.feature_code LIKE ?)",
          Environ::HYDRO_CLASS,
          Environ::STREAM_CODE_PREFIX
        )
        .select(
          "places.geonameid, places.name, places.feature_class, places.feature_code, " \
          "places.country_code, places.admin3_code, places.population, " \
          "places.latitude, places.longitude, places.elevation, " \
          "admin1_regions.name AS admin1_name, admin2_divisions.name AS admin2_name"
        )
        .to_a
    end

# **************************************
# Queries +places_rtree+ and +places+ within +bbox+ for candidate records
# used by {Mtaani::LocationDataset} to resolve administrative anchors and
# weighted geographic features.
#
# @param bbox [Hash{Symbol => Float}] bounding box coordinates
# @return [Array<Mtaani::Place>]
# **************************************
    def self.dataset_candidates_in_box(bbox)
      within_bounding_box(bbox)
        .select(
          :geonameid, :name, :feature_class, :feature_code, :subtype_weight,
          :country_code, :admin1_code, :admin2_code, :population,
          :latitude, :longitude
        )
        .to_a
    end

# **************************************
# Queries +places_rtree+ and +places+ within +bbox+ for geographic features
# with positive +subtype_weight+, excluding +excluded_classes+.
#
# @param bbox [Hash{Symbol => Float}] bounding box coordinates
# @param excluded_classes [Array<String>] feature classes to omit (e.g., A, P)
# @return [Array<Mtaani::Place>]
# **************************************
    def self.feature_candidates_in_box(bbox, excluded_classes:)
      within_bounding_box(bbox)
        .where("places.subtype_weight > 0")
        .where.not(feature_class: excluded_classes)
        .select(
          :geonameid, :name, :feature_class, :feature_code, :subtype_weight,
          :country_code, :admin1_code, :admin2_code, :population,
          :latitude, :longitude
        )
        .to_a
    end

# **************************************
# Returns true when this record represents a populated settlement (+P.*+).
#
# @return [Boolean]
# **************************************
    def populated?
      feature_class == Environ::POPULATED_CLASS
    end

# **************************************
# Constructs an immutable {Mtaani::GeoTag} from this record's WGS84 coordinates.
#
# @return [Mtaani::GeoTag]
# **************************************
    def geotag
      GeoTag.new(lat: latitude, lon: longitude)
    end

# **************************************
# Composite GeoNames feature identifier (e.g., "P.PPL", "H.STM").
#
# @return [String]
# **************************************
    def item_code
      "#{feature_class}.#{feature_code}"
    end

# **************************************
# Projects this +Place+ row into an immutable {Mtaani::PlaceData} value object.
#
# @return [Mtaani::PlaceData]
# **************************************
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

# **************************************
  end   # class
end  # module
