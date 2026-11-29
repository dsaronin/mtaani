# frozen_string_literal: true

require_relative "place_data"

# **************************************
module Mtaani
# **************************************
  # Immutable value object encapsulating the raw spatial lookup result
  # returned by {Mtaani::Place.locate}.
  #
  # Fields:
  # - +local+    [Mtaani::PlaceData, nil] primary populated settlement/locality
  #   within +local_radius_km+, or +nil+ if none matched
  # - +features+ [Array<Mtaani::PlaceData>] nearby natural/cultural features
  #   within +feature_radius_km+ (frozen; empty array if none matched)
# **************************************
  FoundPlace = Data.define(:local, :features) do
    EMPTY_LIST = [].freeze

    def initialize(local: nil, features: EMPTY_LIST)
      frozen_features = features.nil? || features.empty? ? EMPTY_LIST : features.dup.freeze
      super(local: local, features: frozen_features)
    end

    EMPTY_INSTANCE = new(local: nil, features: EMPTY_LIST)

    # Canonical empty sentinel representing an unmatched spatial lookup.
    #
    # @return [Mtaani::FoundPlace]
    def self.empty
      EMPTY_INSTANCE
    end

    def empty?
      local.nil? && features.empty?
    end

    def matched?
      !empty?
    end

    def to_h
      {
        local: local&.to_h,
        features: features.map(&:to_h)
      }
    end

    def to_s
      return "FoundPlace: empty" if empty?

      lines = ["FoundPlace:"]
      lines << "  local: #{local || 'none'}"
      if features.empty?
        lines << "  features: none"
      else
        lines << "  features:"
        features.each { |feat| lines << "    - #{feat}" }
      end
      lines.join("\n")
    end
  end   # Data define

# **************************************
end  # module
