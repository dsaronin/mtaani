# frozen_string_literal: true

require_relative "../../../app/location_cache"

# ***************************************************
module Mtaani
  class Environ
# ***************************************************
    # In-memory runtime state container owned by {Mtaani::Environ}.
    # Preserves the thread-safe {Mtaani::LocationCache} instance across
    # stateless HTTP requests and coordinates state resets on reload.
# ***************************************************
    class SessionState
      attr_reader :location_cache

      def initialize(cache_capacity: Environ.instance.parameters.cache_capacity)
        @location_cache = Mtaani::LocationCache.new(capacity: cache_capacity)
      end

      def clear!
        @location_cache.clear_cache
      end
    end   # class

# ***************************************************
  end  # class
end  # module
