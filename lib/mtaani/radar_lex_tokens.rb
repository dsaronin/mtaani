# frozen_string_literal: true

# **************************************
module Mtaani
# **************************************
  # Immutable 3-tuple (Z, J, X) lexical tokens distilled from GeopopRadar telemetry.
# **************************************
  RadarLexTokens = Data.define(
    :z_tier,
    :j_horizon,
    :x_profile
  )

# **************************************
end  # module
