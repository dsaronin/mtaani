# frozen_string_literal: true

require "active_record"

# **************************************
module Mtaani
# **************************************
  # Abstract ActiveRecord base class for all MTAANI persistence models.
# **************************************
  class ApplicationRecord < ActiveRecord::Base
    self.abstract_class = true
  end   # class

# **************************************
end  # module
