# frozen_string_literal: true

require "yaml"
require_relative "../error"
require_relative "coercion"
require_relative "constants"

# ***************************************************

module Mtaani
  class Environ
# ***************************************************


    Parameters = Data.define(
      :precision,
      :granularity,
      :format,
      :noise_filter,
      :include_pplx,
      :local_radius_km,
      :feature_radius_km,
      :max_features,
      :cache_capacity
    ) do
      extend Coercion

      def self.from_defaults
        new(
          precision: Constants::DEFAULT_PRECISION,
          granularity: Constants::DEFAULT_GRANULARITY,
          format: Constants::DEFAULT_FORMAT,
          noise_filter: Constants::DEFAULT_NOISE_FILTER,
          include_pplx: Constants::DEFAULT_INCLUDE_PPLX,
          local_radius_km: Constants::DEFAULT_LOCAL_RADIUS_KM,
          feature_radius_km: Constants::DEFAULT_FEATURE_RADIUS_KM,
          max_features: Constants::DEFAULT_MAX_FEATURES,
          cache_capacity: Constants::DEFAULT_CACHE_CAPACITY
        )
      end

      def self.load(yaml_path: Constants::DEFAULT_CONFIG_PATH, env: ENV)
        yaml = load_yaml(yaml_path)
        err  = Mtaani::MajorError

        precision         = coerce_int(pick(:precision, "MTAANI_PRECISION", yaml, env, Constants::DEFAULT_PRECISION), Constants::PRECISION_RANGE, :precision, error_class: err)
        granularity       = coerce_enum(pick(:granularity, "MTAANI_GRANULARITY", yaml, env, Constants::DEFAULT_GRANULARITY), Constants::GRANULARITY_MODES, :granularity, error_class: err)
        fmt               = coerce_enum(pick(:format, "MTAANI_FORMAT", yaml, env, Constants::DEFAULT_FORMAT), Constants::FORMAT_MODES, :format, error_class: err)
        noise_filter      = coerce_noise_filter(pick(:noise_filter, "MTAANI_NOISE_FILTER", yaml, env, Constants::DEFAULT_NOISE_FILTER), error_class: err)
        include_pplx      = coerce_bool(pick(:include_pplx, "MTAANI_INCLUDE_PPLX", yaml, env, Constants::DEFAULT_INCLUDE_PPLX), :include_pplx, error_class: err)
        local_radius_km   = coerce_float(pick(:local_radius_km, "MTAANI_LOCAL_RADIUS_KM", yaml, env, Constants::DEFAULT_LOCAL_RADIUS_KM), Constants::RADIUS_KM_RANGE, :local_radius_km, error_class: err)
        feature_radius_km = coerce_float(pick(:feature_radius_km, "MTAANI_FEATURE_RADIUS_KM", yaml, env, Constants::DEFAULT_FEATURE_RADIUS_KM), Constants::RADIUS_KM_RANGE, :feature_radius_km, error_class: err)
        max_features      = coerce_int(pick(:max_features, "MTAANI_MAX_FEATURES", yaml, env, Constants::DEFAULT_MAX_FEATURES), Constants::MAX_FEATURES_RANGE, :max_features, error_class: err)
        cache_capacity    = coerce_int(pick(:cache_capacity, "MTAANI_CACHE_CAPACITY", yaml, env, Constants::DEFAULT_CACHE_CAPACITY), Constants::CACHE_CAPACITY_RANGE, :cache_capacity, error_class: err)

        new(
          precision: precision,
          granularity: granularity,
          format: fmt,
          noise_filter: noise_filter,
          include_pplx: include_pplx,
          local_radius_km: local_radius_km,
          feature_radius_km: feature_radius_km,
          max_features: max_features,
          cache_capacity: cache_capacity
        )
      end

      def self.load_yaml(yaml_path)
        return {} if yaml_path.nil? || yaml_path.empty? || !File.exist?(yaml_path)

        data = YAML.safe_load_file(yaml_path) || {}
        raise Mtaani::MajorError, "Configuration file #{yaml_path} must contain a YAML mapping" unless data.is_a?(Hash)

        data.transform_keys(&:to_sym)
      end

      def self.pick(key, env_key, yaml, env, default)
        raw_env = env[env_key]
        return raw_env if !raw_env.nil? && !raw_env.to_s.strip.empty?
        return yaml[key] if yaml.key?(key) && !yaml[key].nil?

        default
      end

      def to_s
        tier_label = Constants::NOISE_TIERS.dig(noise_filter, :label) || noise_filter.to_s
        [
          "MTAANI Runtime Parameters",
          "-------------------------",
          Kernel.format("%-20s %s", "precision:", precision),
          Kernel.format("%-20s %s", "granularity:", granularity),
          Kernel.format("%-20s %s", "format:", self.format),
          Kernel.format("%-20s %s (%s)", "noise_filter:", noise_filter, tier_label),
          Kernel.format("%-20s %s", "include_pplx:", include_pplx),
          Kernel.format("%-20s %.1f km", "local_radius_km:", local_radius_km),
          Kernel.format("%-20s %.1f km", "feature_radius_km:", feature_radius_km),
          Kernel.format("%-20s %s", "max_features:", max_features),
          Kernel.format("%-20s %s", "cache_capacity:", cache_capacity)
        ].join("\n") + "\n"
      end

    end    # data define

# ***************************************************
  end   # class
end   #  module
