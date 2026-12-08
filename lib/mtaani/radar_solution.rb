# frozen_string_literal: true

require_relative "gravity_arrow"
require_relative "radar_lex_tokens"

# **************************************
module Mtaani
# **************************************
  # Immutable classification result emitted by Mtaani::Classify#geo_classify.
# **************************************
  RadarSolution = Data.define(
    :population_class,
    :geometry_class,
    :is_urban,
    :feature_capture_radius,
    :gravity_arrow,
    :radar_lex_tokens,
    :transition_path
  ) do
    def tuple
      [population_class, geometry_class]
    end
  end

# **************************************
end  # module
