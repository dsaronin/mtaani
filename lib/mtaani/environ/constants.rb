# frozen_string_literal: true

module Mtaani
  class Environ
# *********************************************************
    module Constants

      # Physical & Spatial Constants (Metric)
      EARTH_RADIUS_KM      = 6371.0
      KM_PER_DEGREE_LAT    = 111.32
      MIN_POLAR_COS_LAT    = 0.01
      DISTANCE_DECIMALS    = 2
      DEG_TO_RAD           = Math::PI / 180.0
      POPULATED_CLASS      = "P"
      PPLX_CODE            = "PPLX"

      # Validation Ranges
      LAT_RANGE            = (-90.0..90.0).freeze
      LON_RANGE            = (-180.0..180.0).freeze
      PRECISION_RANGE      = (0..6).freeze
      MAX_FEATURES_RANGE   = (0..10).freeze
      RADIUS_KM_RANGE      = (0.1..500.0).freeze
      CACHE_CAPACITY_RANGE = (1..1000).freeze
      NOISE_TIER_RANGE     = (0..4).freeze
      ISO_ALPHA2_PATTERN     = /\A[A-Z]{2}\z/
      ALL_COUNTRIES_DATASET  = "allCountries"
      GEONAMES_DUMP_BASE_URL = "https://download.geonames.org/export/dump"
      MAX_HTTP_REDIRECTS     = 5
      GEONAMES_REFERENCE_FILES = {
        countries:     "countryInfo.txt",
        admin1:        "admin1CodesASCII.txt",
        admin2:        "admin2Codes.txt",
        feature_codes: "featureCodes_en.txt"
      }.freeze

      # Domain Enumerations
      FORMAT_MODES      = %i[short long full debug].freeze

      # Text Formatting Constants
      DISPLAY_LABEL_WIDTH = -20
      NIL_DISPLAY         = "nil"

      # ********************************************************
      # ***  IMPORTER-LOADER ***********************************
      # ********************************************************
      # GeoNames TSV Column Offsets (0-indexed)
      # ********************************************************
      GEONAMES_PLACE_COLS = {
        geoname_id:        0,
        name:              1,
        ascii_name:        2,
        alternate_names:   3,
        latitude:          4,
        longitude:         5,
        feature_class:     6,
        feature_code:      7,
        country_code:      8,
        cc2:               9,
        admin1_code:      10,
        admin2_code:      11,
        admin3_code:      12,
        admin4_code:      13,
        population:       14,
        elevation:        15,
        dem:              16,
        timezone:         17,
        modification_date: 18
      }.freeze

      GEONAMES_COUNTRY_COLS = {
        iso:        0,
        name:       4,
        geoname_id: 16
      }.freeze

      GEONAMES_ADMIN_COLS = {
        code:       0,
        name:       1,
        ascii_name: 2,
        geoname_id: 3
      }.freeze

      GEONAMES_FEATURE_CODE_COLS = {
        code:        0,
        name:        1,
        description: 2
      }.freeze

      # Pareto Whitelist Thresholds & Sentinel Values
      PARETO_TOP_PERCENT                = 20.0
      MIN_UNCONDITIONAL_SUBTYPE_WEIGHT  = 20
      POPULARITY_COUNT_CUTOFF           = 1
      ELEVATION_SENTINEL                = -9999
      PERCENT_SCALE                    = 100.0
      TSV_FIELD_SEPARATOR              = "\t"
      TSV_ENCODING                     = "UTF-8"
      FEATURE_KEY_SEPARATOR            = "."
      ALT_NAME_DELIMITER               = ","
      PARETO_KEY_PAD                   = 10
      PARETO_COUNT_PAD                 = 10

      # --------------------------------------------------------
      # ***  vvvvvvvvv   ***  DEPRECATED ***  vvvvvvvvv   ***
      # --------------------------------------------------------
      NOISE_TIERS = {
        0 => { key: :none,     label: "none",     description: "All GeoNames records unfiltered" }.freeze,
        1 => { key: :minimal,  label: "minimal",  description: "Excludes micro-infrastructure noise" }.freeze,
        2 => { key: :standard, label: "standard", description: "Populated places, parks/reserves, hydro/topo, notable landmarks" }.freeze,
        3 => { key: :notable,  label: "notable",  description: "Established towns/cities and significant natural or historic features" }.freeze,
        4 => { key: :major,    label: "major",    description: "Major cities/capitals, national parks/forests, major peaks and water bodies" }.freeze
      }.freeze

      NOISE_TIER_BY_KEY = NOISE_TIERS.each_with_object({}) do |(level, meta), acc|
        acc[meta[:key]] = level
      end.freeze

      GRANULARITY_MODES = %i[population landmark].freeze

      # --------------------------------------------------------
      # Ranked Feature Preference Weights (higher weight = higher priority within feature_radius_km)
      # ***  vvvvvvvvv   ***  DEPRECATED ***  vvvvvvvvv   ***
      # --------------------------------------------------------
      FEATURE_PRIORITY_WEIGHTS = {
        "L.PRK"  => 100,
        "L.RESF" => 100,
        "L.RES"  => 85,
        "L.RGNE" => 80,
        "L"      => 70,
        "S.MNMT" => 75,
        "S.RUIN" => 75,
        "S.HTL"  => 70,
        "S.MUS"  => 70,
        "S"      => 55,
        "H.LK"   => 65,
        "H.BAY"  => 65,
        "H.FLLS" => 65,
        "T.MT"   => 65,
        "T.PK"   => 65,
        "H"      => 50,
        "T"      => 50,
        "H.STM"  => 40,
        "R"      => 15
      }.freeze

      # Fallback Network, Path & Operational Defaults
      DEFAULT_HOST              = "127.0.0.1"
      DEFAULT_PORT              = 9292
      DEFAULT_DB_PATH           = "data/geonames.sqlite3"
      DEFAULT_STAGING_DIR       = "tmp/staging"
      STAGING_DB_FILENAME           = "geonames_staging.sqlite3"
      INGEST_BATCH_SIZE             = 500
      DEFAULT_FEATURE_WEIGHT        = 30
      POPULATED_BASE_WEIGHT         = 60
      MAJOR_POPULATION_THRESHOLD    = 100_000
      NOTABLE_POPULATION_THRESHOLD  = 10_000
      STANDARD_POPULATION_THRESHOLD = 500
      MAJOR_FEATURE_CODES           = %w[P.PPLC P.PPLA L.PRK L.RESF].freeze
      NOTABLE_FEATURE_CODES         = %w[P.PPLA2 P.PPLA3 L.RES L.RGNE S.MNMT S.RUIN S.MUS H.LK H.BAY H.FLLS T.MT T.PK].freeze
      STANDARD_FEATURE_CLASSES      = %w[P L H T S].freeze
      MINIMAL_EXCLUDED_CODES        = %w[S.BSTN S.BLDG S.FRM S.HSE S.ML S.PS S.RSTN R.RD R.ST].freeze
      DEFAULT_CONFIG_PATH       = "config/mtaani.yml"
      DB_BUSY_TIMEOUT_MS        = 5000

      DEFAULT_PRECISION         = 3
      DEFAULT_GRANULARITY       = GRANULARITY_MODES[0]
      DEFAULT_FORMAT            = FORMAT_MODES[0]
      DEFAULT_NOISE_FILTER      = NOISE_TIER_BY_KEY[:standard]
      DEFAULT_INCLUDE_PPLX      = true
      DEFAULT_LOCAL_RADIUS_KM    = 15.0
      DEFAULT_FEATURE_RADIUS_KM  = 5.0
      DEFAULT_MAX_FEATURES       = 3
      MAX_ENVELOPE_KM            = 60.0
      POP_MATRIX_RADII_KM        = [5.0, 10.0, 20.0, MAX_ENVELOPE_KM].freeze
      POP_MATRIX_FEATURE_CLASSES = %w[A P].freeze
      DEFAULT_CACHE_CAPACITY     = 10

      # GeopopRadar Spatial Stencil & Empirical Field Constants (Draft v0.6)
      LENS_RADII_KM            = [5.0, 10.0, 20.0].freeze
      SPOT_PROXY_RADIUS_KM     = 5.0
      HEX_SPACING_KM           = 30.0
      STENCIL_SAMPLE_RADIUS_KM = 20.0
      HEX_VERTEX_COUNT         = 6
      HEX_ANGLES_RAD           = (0...HEX_VERTEX_COUNT).map { |k| k * Math::PI / 3.0 }.freeze
      HEX_AZIMUTHS_DEG         = (0...HEX_VERTEX_COUNT).map { |k| k * 60.0 }.freeze
      PULL_SOFTENING_KM        = 4.5
      PULL_DIST_EXPONENT       = 2.0
      PULL_REF_MAX             = 550_000.0
      PULL_WEIGHT_EXPONENT     = 0.48
      WEIGHT_SCALE_MIN         = 1
      WEIGHT_SCALE_MAX         = 100
      LOG_MASS_OFFSET          = 1.0
      LAPLACIAN_NUMERATOR      = 2.0
      LAPLACIAN_DENOMINATOR    = 3.0
      MIN_NORM_DENOMINATOR     = 1.0
      RAD_TO_DEG               = 180.0 / Math::PI
      FULL_CIRCLE_DEG          = 360.0

      # Mtaani::Classify Rules, Structure Allowlist, Z-Bounds & Lexical Constants
      CLASSIFICATION_RULES_PATH = File.expand_path("../../../config/location_classification_rules.txt", __dir__).freeze

      SETTLEMENT_STRUCTURE_CODES = %w[
        ADMF AIRF AIRP BLDG BUSTN CTHSE GOVL HSP HTL
        LIBR MALL MFG MN MUS OBS OBSR PAL PRT
        RET RSTN STDM THTR UNIV USGE
      ].freeze

POPULATION_CLASSES = %i[
        desolate
        remote
        rural
        village
        town
        city
        metro
      ].freeze

      GEOMETRY_CLASSES = %i[
        core
        coastal
        expanse
        corridor
        fringe
        wall
        saddle
        island
        wilderness
        desolate
      ].freeze

      Z_POP_BOUNDS = {
        z_null:   0..0,
        z_sparse: 1...50_000,
        z_rural:  50_000...100_000,
        z_town:   100_000...1_000_000,
        z_city:   1_000_000...5_000_000
      }.freeze

      GEO_TOKENS = {
        z_tier:    %i[z_null z_sparse z_rural z_town z_city z_metro].freeze,
        j_horizon: %i[j_null j_sparse j_sheet j_linear j_outward j_edge_in j_edge_out j_central].freeze,
        x_profile: %i[x_empty x_fringe x_point_core x_sheet_core x_sparse].freeze
      }.freeze

      RADAR_LEXER_THRESHOLDS = {
        s5_pos_min_count:              5,
        j_sparse_max_dens20:           5.0,
        j_negligible_dens20:           1.0,
        j_wilderness_max_dens20:       50.0,
        j_expanse_min_mean_dens20:     25.0,
        j_expanse_band_tolerance:      0.50,
        j_expanse_min_matching_lenses: 6,
        j_linear_min_dens20:           25.0,
        j_linear_flank_ratio:          0.25,
        j_inner_corridor_min_dens5:    250.0,
        j_inner_corridor_flank_ratio:  0.15,
        j_outward_max_x_wt:            2,
        j_saddle_min_dens20:           25.0,
        j_saddle_flank_ratio:          0.55,
        j_saddle_x_ratio:              0.50,
        j_edge_min_dens20:             25.0,
        j_coastal_min_empty_sectors:   3,
        j_coastal_max_empty_sectors:   4,
        j_island_min_empty_sectors:    4,
        j_edge_in_min_x_dens20:        60.0,
        j_edge_in_min_x_wt:            15,
        j_central_max_j_ratio:         0.40,
        x_negligible_pop10:            500,
        x_wall_city_min_dens20:        2000.0,
        z_rural_expanse_max_dens60:    60.0,
        x_village_min_pop:             5_000,
        x_village_max_pop:             100_000,
        x_village_min_dens10:          50.0,
        x_village_corridor_max_pop5:   50_000,
        x_rural_corridor_max_pop10:    25_000,
        x_expanse_city_max_pop10:      1_000_000,
        x_rim_offset_min_km:           0.8,
        x_sparse_coastal_offset_km:    3.0,
        x_fringe_min_z_cap_pct:        50.0,
        x_fringe_min_dens10:           500.0,
        x_point_min_dens5:             500.0,
        x_point_taper_ratio:           2.5,
        x_sheet_min_dens5:             60.0
      }.freeze

    end  # module

# *********************************************************
  end  # class
end  # module
