# frozen_string_literal: true

require_relative "gravity_arrow"
require_relative "radar_lex_tokens"

# **************************************
module Mtaani
# **************************************
  # Immutable classification result emitted by Mtaani::Classify#geo_classify.
# **************************************
  RadarSolution = Data.define(
    :geo_pop_type,
    :is_urban,
    :feature_capture_radius,
    :gravity_arrow,
    :radar_lex_tokens,
    :transition_path
  )

# **************************************
end  # module
