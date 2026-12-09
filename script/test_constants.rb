#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../lib/mtaani/environ"

env = Mtaani::Environ.instance

raise "EARTH_RADIUS_KM mismatch" unless Mtaani::Environ::EARTH_RADIUS_KM == 6371.0
raise "FORMAT_MODES not frozen" unless Mtaani::Environ::FORMAT_MODES.frozen?
raise "GEO_TOKENS not frozen" unless Mtaani::Environ::GEO_TOKENS.frozen?
raise "Z_POP_BOUNDS not frozen" unless Mtaani::Environ::Z_POP_BOUNDS.frozen?

raise "DEFAULT_PRECISION mismatch" unless Mtaani::Environ::DEFAULT_PRECISION == 3
raise "DEFAULT_CACHE_CAPACITY mismatch" unless Mtaani::Environ::DEFAULT_CACHE_CAPACITY == 10
raise "Environ host fallback mismatch" unless env.host == Mtaani::Environ::DEFAULT_HOST

puts "PASS: Mtaani::Environ::Constants loaded, frozen, and accessible via Mtaani::Environ"

