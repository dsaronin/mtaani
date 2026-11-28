# frozen_string_literal: true

require_relative "environ"
require_relative "location_data"

# **************************************
module Mtaani
# **************************************
  # Thread-safe, bounded LRU cache storing resolved {Mtaani::LocationData}
  # value objects ordered from least-recently-used (index 0) to
  # most-recently-used (index -1).
  #
  # All cache equivalence checks delegate strictly to {LocationData#match?},
  # keeping {LocationData} completely decoupled from caching mechanics.
# **************************************
  class LocationCache
    include Environ::Coercion

    Constants = Environ::Constants

    def initialize(capacity: Environ.instance.parameters.cache_capacity)
      @capacity = coerce_int(capacity, Constants::CACHE_CAPACITY_RANGE, :capacity, error_class: Mtaani::MajorError)
      @cache    = []
      @mutex    = Mutex.new
      @hits     = 0
      @misses   = 0
    end

    # Searches for an entry matching +target+ via {LocationData#match?}.
    # Promotes a matched entry to most-recently-used and increments hits;
    # increments misses and returns nil when absent.
    def locate_in_cache(target)
      validate_location_data!(target)

      @mutex.synchronize do
        idx = @cache.index { |entry| entry.match?(target) }
        if idx
          @hits += 1
          promote_to_mru(idx)
        else
          @misses += 1
          nil
        end
      end
    end

    # Inserts +location_data+ at the most-recently-used position, evicting the
    # least-recently-used entry if capacity is reached. If a matching entry
    # already exists, treats it as a no-op, promotes it to MRU, and records a hit.
    def add_to_cache(location_data)
      validate_location_data!(location_data)

      @mutex.synchronize do
        idx = @cache.index { |entry| entry.match?(location_data) }
        if idx
          @hits += 1
          return promote_to_mru(idx)
        end

        @cache.shift while @cache.size >= @capacity
        @cache.push(location_data)
        location_data
      end
    end

    # Removes any cached entry matching +target+.
    def remove_from_cache(target)
      validate_location_data!(target)

      @mutex.synchronize do
        !@cache.reject! { |entry| entry.match?(target) }.nil?
      end
    end

    # Empties all cached entries and resets hit/miss counters.
    def clear_cache
      @mutex.synchronize do
        @cache.clear
        @hits   = 0
        @misses = 0
      end
      true
    end

    def size
      @mutex.synchronize { @cache.size }
    end

    def hits
      @mutex.synchronize { @hits }
    end

    def misses
      @mutex.synchronize { @misses }
    end

    def to_h
      @mutex.synchronize do
        {
          size: @cache.size,
          hits: @hits,
          misses: @misses
        }
      end
    end

    def to_s
      status = to_h
      [
        "MTAANI Location Cache",
        "---------------------",
        Kernel.format("%-20s %s", "size:", status[:size]),
        Kernel.format("%-20s %s", "hits:", status[:hits]),
        Kernel.format("%-20s %s", "misses:", status[:misses])
      ].join("\n") + "\n"
    end

    private

    def validate_location_data!(obj)
      raise Mtaani::MinorError, "Expected Mtaani::LocationData, got #{obj.class}" unless obj.is_a?(LocationData)
    end

    def promote_to_mru(idx)
      entry = @cache.delete_at(idx)
      @cache.push(entry)
      entry
    end
  end   # class

# **************************************
end  # module
