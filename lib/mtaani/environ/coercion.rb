# frozen_string_literal: true

require_relative "../error"
require_relative "constants"
# ****************************************************

module Mtaani
  class Environ
# ****************************************************
    # Shared strict type-coercion and range-validation helpers.
    #
    # Callers supply +error_class:+ to match fault severity:
    # - Mtaani::Environ::Parameters (lib/mtaani/environ/parameters.rb) -> Mtaani::MajorError
    #   (startup/configuration faults from ENV or config/mtaani.yml)
    # - Mtaani::LocationData (lib/mtaani/location_data.rb) -> Mtaani::MinorError
    #   (recoverable per-request query parameter validation faults)
# ****************************************************
    module Coercion
# ****************************************************

      def coerce_int(val, range, name, error_class: Mtaani::MajorError)
        raise error_class, "Invalid integer for #{name}: #{val.inspect}" if val.is_a?(String) && val.strip.empty?

        num = Integer(val)
        raise error_class, "#{name} (#{num}) out of range #{range}" unless range.include?(num)

        num
      rescue ArgumentError, TypeError
        raise error_class, "Invalid integer for #{name}: #{val.inspect}"
      end

      def coerce_float(val, range, name, error_class: Mtaani::MajorError)
        raise error_class, "Invalid float for #{name}: #{val.inspect}" if val.is_a?(String) && val.strip.empty?

        num = Float(val)
        raise error_class, "#{name} (#{num}) out of range #{range}" unless range.include?(num)

        num
      rescue ArgumentError, TypeError
        raise error_class, "Invalid float for #{name}: #{val.inspect}"
      end

      def coerce_bool(val, name, error_class: Mtaani::MajorError)
        return val if val == true || val == false

        case val.to_s.strip.downcase
        when "true", "1", "yes" then true
        when "false", "0", "no" then false
        else
          raise error_class, "Invalid boolean for #{name}: #{val.inspect}"
        end
      end

      def coerce_enum(val, allowed, name, error_class: Mtaani::MajorError)
        sym = val.to_s.strip.downcase.to_sym
        raise error_class, "Invalid #{name}: #{val.inspect} (allowed: #{allowed.join(', ')})" unless allowed.include?(sym)

        sym
      end

      def coerce_noise_filter(val, error_class: Mtaani::MajorError)
        str = val.to_s.strip.downcase
        if Constants::NOISE_TIER_BY_KEY.key?(str.to_sym)
          Constants::NOISE_TIER_BY_KEY[str.to_sym]
        else
          coerce_int(val, Constants::NOISE_TIER_RANGE, :noise_filter, error_class: error_class)
        end
      end

# ****************************************************
    end  # module 
  end  # class
end   # module
