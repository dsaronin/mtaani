# frozen_string_literal: true

require_relative "../../lib/mtaani/geo_tag"

# Shared data-driven test matrices for Mtaani::LocationData validation.
#
# Consumers:
# - script/test_location_data.rb (in-process unit verification + #to_s output)
# - script/test_phase4.rb (live HTTP GET /locate verification)
module LocationDataCases
  VALID_CASES = [
    {
      label: "bare coordinates with symbol keys (inherits Environ defaults)",
      params: { lat: "38.774182", lon: "-120.296419" },
      expected: {
        raw_geotag: Mtaani::GeoTag.new(lat: 38.774182, lon: -120.296419),
        target_geotag: Mtaani::GeoTag.new(lat: 38.774, lon: -120.296),
        precision: 3,
        granularity: :population,
        format: :short,
        noise_filter: 2,
        include_pplx: true,
        local_radius_km: 15.0,
        feature_radius_km: 5.0,
        max_features: 3,
        cache_key: "38.774|-120.296"
      }
    },
    {
      label: "string keys with all optional query overrides",
      params: {
        "lat" => "-6.792354",
        "lon" => "39.208328",
        "precision" => "4",
        "granularity" => "landmark",
        "format" => "short",
        "noise_filter" => "notable",
        "include_pplx" => "false",
        "local_radius_km" => "22.5",
        "feature_radius_km" => "8.0",
        "max_features" => "5"
      },
      expected: {
        raw_geotag: Mtaani::GeoTag.new(lat: -6.792354, lon: 39.208328),
        target_geotag: Mtaani::GeoTag.new(lat: -6.7924, lon: 39.2083),
        precision: 4,
        granularity: :landmark,
        format: :short,
        noise_filter: 3,
        include_pplx: false,
        local_radius_km: 22.5,
        feature_radius_km: 8.0,
        max_features: 5,
        cache_key: "-6.7924|39.2083"
      }
    },
    {
      label: "trailing zero preservation in cache_key",
      params: { lat: "41.0001", lon: "28.9002", precision: 3 },
      expected: {
        raw_geotag: Mtaani::GeoTag.new(lat: 41.0001, lon: 28.9002),
        target_geotag: Mtaani::GeoTag.new(lat: 41.0, lon: 28.9),
        precision: 3,
        cache_key: "41.000|28.900"
      }
    },
    {
      label: "lower-bound max_features (0 suppresses secondary features)",
      params: { lat: "38.7741", lon: "-120.2961", max_features: "0" },
      expected: {
        max_features: 0,
        cache_key: "38.774|-120.296"
      }
    }
  ].freeze

  # Pairs testing spatial-cell equivalence (#match?) across GPS jitter and precision boundaries.
  MATCH_PAIRS = [
    {
      label: "GPS jitter within same precision-3 cell matches",
      a: { lat: "38.7741", lon: "-120.2961", precision: 3 },
      b: { lat: "38.7744", lon: "-120.2964", precision: 3 },
      expected_match: true
    },
    {
      label: "same coordinates at different precisions do not match",
      a: { lat: "41.0001", lon: "28.9002", precision: 3 },
      b: { lat: "41.0001", lon: "28.9002", precision: 2 },
      expected_match: false
    },
    {
      label: "distinct spatial cells do not match",
      a: { lat: "38.7741", lon: "-120.2961", precision: 3 },
      b: { lat: "38.7800", lon: "-120.3000", precision: 3 },
      expected_match: false
    }
  ].freeze

  INVALID_CASES = [
    {
      label: "non-Hash input",
      params: "lat=38.77&lon=-120.29",
      error_match: "Hash",
      http: false
    },
    {
      label: "non-String/Symbol parameter key",
      params: { 123 => "38.77", lon: "-120.29" },
      error_match: "Invalid parameter key",
      http: false
    },
    {
      label: "missing lat",
      params: { lon: "-120.296" },
      error_match: "Missing required parameter: lat",
      http: true
    },
    {
      label: "missing lon",
      params: { lat: "38.774" },
      error_match: "Missing required parameter: lon",
      http: true
    },
    {
      label: "blank lat string",
      params: { lat: "   ", lon: "-120.296" },
      error_match: "Missing required parameter: lat",
      http: true
    },
    {
      label: "non-numeric lat",
      params: { lat: "oakland", lon: "-120.296" },
      error_match: "Invalid float for lat",
      http: true
    },
    {
      label: "latitude out of range (> 90)",
      params: { lat: "91.5", lon: "-120.296" },
      error_match: "lat",
      http: true
    },
    {
      label: "longitude out of range (< -180)",
      params: { lat: "38.774", lon: "-181.0" },
      error_match: "lon",
      http: true
    },
    {
      label: "precision out of range",
      params: { lat: "38.774", lon: "-120.296", precision: "99" },
      error_match: "precision",
      http: true
    },
    {
      label: "invalid granularity enum",
      params: { lat: "38.774", lon: "-120.296", granularity: "galaxy" },
      error_match: "Invalid granularity",
      http: true
    },
    {
      label: "invalid format enum",
      params: { lat: "38.774", lon: "-120.296", format: "xml" },
      error_match: "Invalid format",
      http: true
    },
    {
      label: "invalid noise_filter token",
      params: { lat: "38.774", lon: "-120.296", noise_filter: "loud" },
      error_match: "noise_filter",
      http: true
    },
    {
      label: "invalid boolean for include_pplx",
      params: { lat: "38.774", lon: "-120.296", include_pplx: "maybe" },
      error_match: "Invalid boolean for include_pplx",
      http: true
    },
    {
      label: "negative local_radius_km",
      params: { lat: "38.774", lon: "-120.296", local_radius_km: "-5.0" },
      error_match: "local_radius_km",
      http: true
    },
    {
      label: "out-of-range max_features (< 0)",
      params: { lat: "38.774", lon: "-120.296", max_features: "-1" },
      error_match: "max_features",
      http: true
    },
    {
      label: "out-of-range max_features (> 10)",
      params: { lat: "38.774", lon: "-120.296", max_features: "11" },
      error_match: "max_features",
      http: true
    }
  ].freeze
end
