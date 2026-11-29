# frozen_string_literal: true

require "json"
require_relative "environ"
require_relative "geo_place"

# **************************************
module Mtaani
# **************************************
  # Immutable geographic result value object encapsulating uniform arrays of
  # {Mtaani::GeoPlace} entries across five standardized slots:
  # +:nation+, +:region+, +:admins+, +:local+, and +:features+.
  #
  # Delegates format rendering (:short, :long, :full, :debug) uniformly to
  # its contained {Mtaani::GeoPlace} elements.
# **************************************
  GeoData = Data.define(:nation, :region, :admins, :local, :features) do
    include Environ::Coercion

    def initialize(nation: [], region: [], admins: [], local: [], features: [])
      super(
        nation:   normalize_places(:nation, nation),
        region:   normalize_places(:region, region),
        admins:   normalize_places(:admins, admins),
        local:    normalize_places(:local, local),
        features: normalize_places(:features, features)
      )
    end

    def self.empty
      @empty ||= new.freeze
    end

    def empty?
      self.class.members.all? { |slot| public_send(slot).empty? }
    end

    def matched?
      !empty?
    end

    def [](key)
      slot = key.is_a?(String) ? key.to_sym : key
      self.class.members.include?(slot) ? public_send(slot) : nil
    end

    def to_h(format: Environ::Constants::DEFAULT_FORMAT)
      fmt   = validate_format!(format)
      slots = map_slots { |places| places.map { |gp| gp.to_h(format: fmt) } }
      return slots unless fmt == :debug

      {
        class:  self.class.name,
        empty:  empty?,
        frozen: frozen?
      }.merge(slots)
    end

    def to_json(*args, format: Environ::Constants::DEFAULT_FORMAT)
      to_h(format: format).to_json(*args)
    end

    def to_s(format: Environ::Constants::DEFAULT_FORMAT)
      fmt     = validate_format!(format)
      header  = "#{Environ::APP_NAME} GeoData (#{fmt})"
      divider = "-" * header.length
      width   = Environ::Constants::DISPLAY_LABEL_WIDTH

      lines = [header, divider]
      lines << Kernel.format("%#{width}s %s", "inspect:", inspect) if fmt == :debug

      self.class.members.each do |slot|
        places = public_send(slot)
        rendered = places.empty? ? "[]" : places.map { |gp| gp.to_s(format: fmt) }.join("; ")
        lines << Kernel.format("%#{width}s %s", "#{slot}:", rendered)
      end

      "#{lines.join("\n")}\n"
    end

    private

    def map_slots(&block)
      self.class.members.each_with_object({}) do |slot, acc|
        acc[slot] = block.call(public_send(slot))
      end
    end

    def normalize_places(slot, entries)
      return [].freeze if entries.nil?

      unless entries.is_a?(Array)
        raise Mtaani::MinorError, "Invalid GeoData #{slot}: expected Array of Mtaani::GeoPlace, got #{entries.class}"
      end

      entries.map do |entry|
        unless entry.is_a?(GeoPlace)
          raise Mtaani::MinorError, "Invalid GeoData #{slot} element: expected Mtaani::GeoPlace, got #{entry.class}"
        end

        entry
      end.freeze
    end

    def validate_format!(format)
      coerce_enum(format, Environ::Constants::FORMAT_MODES, :format, error_class: Mtaani::MinorError)
    end
  end   # Data

# **************************************
end  # module
