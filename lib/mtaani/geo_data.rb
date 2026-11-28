# frozen_string_literal: true

require "json"
require_relative "environ"

# **************************************
module Mtaani
# **************************************
  # Deeply immutable geographic result value object encapsulating resolved
  # administrative hierarchy, primary local place, and nearby ranked features.
  #
  # Owns human-readable extraction and formatting across all {FORMAT_MODES}
  # (:short, :long, :full, :debug), while remaining strictly decoupled from
  # SQLite persistence, spatial query radii, and caching mechanics.
# **************************************
  GeoData = Data.define(:nation, :region, :admins, :local, :features) do
    include Environ::Coercion

    def initialize(nation: nil, region: nil, admins: [], local: nil, features: [])
      super(
        nation:   deep_freeze(nation),
        region:   deep_freeze(region),
        admins:   deep_freeze(admins || []),
        local:    deep_freeze(local),
        features: deep_freeze(features || [])
      )
    end

    def self.empty
      @empty ||= new.freeze
    end

    def empty?
      nation.nil? && region.nil? && admins.empty? && local.nil? && features.empty?
    end

    def matched?
      !empty?
    end

    def to_h(format: Environ::Constants::DEFAULT_FORMAT)
      fmt = validate_format!(format)

      case fmt
      when :short
        {
          local:  local&.[](:name),
          region: region&.[](:code),
          nation: nation&.[](:code)
        }
      when :long
        {
          local:  local&.[](:name),
          region: region&.[](:name),
          nation: nation&.[](:name)
        }
      when :full
        {
          nation:   nation,
          region:   region,
          admins:   admins,
          local:    local,
          features: features
        }
      when :debug
        {
          class:    self.class.name,
          empty:    empty?,
          frozen:   frozen?,
          nation:   nation,
          region:   region,
          admins:   admins,
          local:    local,
          features: features
        }
      end
    end

    def to_json(*args, format: Environ::Constants::DEFAULT_FORMAT)
      to_h(format: format).to_json(*args)
    end

    def to_s(format: Environ::Constants::DEFAULT_FORMAT)
      fmt     = validate_format!(format)
      payload = to_h(format: fmt)
      header  = "#{Environ::APP_NAME} GeoData (#{fmt})"
      divider = "-" * header.length
      width   = Environ::Constants::DISPLAY_LABEL_WIDTH

      lines = [header, divider]
      lines << Kernel.format("%#{width}s %s", "inspect:", inspect) if fmt == :debug

      payload.each do |key, val|
        formatted_val = val.nil? ? Environ::Constants::NIL_DISPLAY : val.inspect
        lines << Kernel.format("%#{width}s %s", "#{key}:", formatted_val)
      end

      "#{lines.join("\n")}\n"
    end

    private

    def validate_format!(format)
      coerce_enum(format, Environ::Constants::FORMAT_MODES, :format, error_class: Mtaani::MinorError)
    end

    def deep_freeze(obj)
      case obj
      when Hash
        obj.each_with_object({}) do |(k, v), copy|
          copy[deep_freeze(k)] = deep_freeze(v)
        end.freeze
      when Array
        obj.map { |el| deep_freeze(el) }.freeze
      else
        obj.frozen? ? obj : obj.dup.freeze
      end
    end
  end   # Data

# **************************************
end  # module
