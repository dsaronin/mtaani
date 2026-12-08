# frozen_string_literal: true

# **************************************
module Mtaani
# **************************************
  # Immutable compiled row from config/location_classification_rules.txt.
# **************************************
  StateTransitionRule = Data.define(
    :from,
    :guards,
    :to,
    :terminal,
    :is_urban,
    :feature_capture_radius
  )

# **************************************
end  # module
