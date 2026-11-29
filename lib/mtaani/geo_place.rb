# frozen_string_literal: true

require "json"
require_relative "environ"
require_relative "error"

# **************************************
module Mtaani
# **************************************
  # Uniform, immutable geographic entry value object shared across all
  # Mtaani::GeoData slots (nation, region, admins, local, features).
  #
  # Owns its own format-specific projection (:short, :long, :full, :debug)
  # across {#to_h}, {#to_s}, and {#to_json}.
# **************************************
  GeoPlace = Data.define(:name, :code, :distance) do
    include Environ::Coercion

    def initialize(name:, code: nil, distance: nil)
      super(
        name:     validate_name!(name),
        code:     validate_code!(code),
        distance: validate_distance!(distance)
      )
    end

    def to_h(format: Environ::Constants::DEFAULT_FORMAT)
      fmt = validate_format!(format)

      case fmt
      when :short
        short_label
      when :long
        name
      when :full
        {
          name:     name,
          code:     code,
          distance: distance
        }
      when :debug
        {
          class:    self.class.name,
          frozen:   frozen?,
          name:     name,
          code:     code,
          distance: distance
        }
      end
    end

    def to_json(*args, format: Environ::Constants::DEFAULT_FORMAT)
      to_h(format: format).to_json(*args)
    end

    def to_s(format: Environ::Constants::DEFAULT_FORMAT)
      fmt = validate_format!(format)

      case fmt
      when :short
        short_label
      when :long
        name
      when :full, :debug
        details = []
        details << code if code
        details << "#{distance} km" unless distance.nil?
        base = details.empty? ? name : "#{name} (#{details.join(', ')})"
        fmt == :debug ? "[#{self.class.name}] #{base}" : base
      end
    end

    private

    def short_label
      return code if code&.match?(Environ::Constants::ISO_ALPHA2_PATTERN)

      name.split.first
    end

    def validate_format!(format)
      coerce_enum(format, Environ::Constants::FORMAT_MODES, :format, error_class: Mtaani::MinorError)
    end

    def validate_name!(val)
      unless val.is_a?(String) && !val.strip.empty?
        raise Mtaani::MinorError, "Invalid GeoPlace name: expected non-empty String, got #{val.inspect}"
      end

      val.frozen? ? val : val.dup.freeze
    end

    def validate_code!(val)
      return nil if val.nil?

      unless val.is_a?(String)
        raise Mtaani::MinorError, "Invalid GeoPlace code: expected String or nil, got #{val.class}"
      end

      return nil if val.strip.empty?

      val.frozen? ? val : val.dup.freeze
    end

    def validate_distance!(val)
      return nil if val.nil?

      unless val.is_a?(Numeric) && val.to_f.finite?
        raise Mtaani::MinorError, "Invalid GeoPlace distance: expected finite Numeric or nil, got #{val.inspect}"
      end

      dist = val.to_f.round(Environ::Constants::DISTANCE_DECIMALS)
      raise Mtaani::MinorError, "Invalid GeoPlace distance: cannot be negative (#{dist})" if dist.negative?

      dist
    end
  end   # Data

# **************************************
end  # module
