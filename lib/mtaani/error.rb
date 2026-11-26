# frozen_string_literal: true

module Mtaani
  class MtaaniError < StandardError; end

  class MajorError < MtaaniError
    def initialize(msg = "MAJOR configuration error")
      super(msg)
    end
  end

  class MinorError < MtaaniError
    def initialize(msg = "minor operational error")
      super(msg)
    end
  end
end
