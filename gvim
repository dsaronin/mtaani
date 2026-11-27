#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../lib/mtaani/environ"

env = Mtaani::Environ.instance

raise "EARTH_RADIUS_KM mismatch" unless Mtaani::Environ::EARTH_RADIUS_KM == 6371.0
raise "GRANULARITY_MODES not frozen" unless Mtaani::Environ::GRANULARITY_MODES.frozen?
raise "FORMAT_MODES not frozen" unless Mtaani::Environ::FORMAT_MODES.frozen?
raise "NOISE_TIERS not frozen" unless Mtaani::Environ::NOISE_TIERS.frozen?
raise "FEATURE_PRIORITY_WEIGHTS not frozen" unless Mtaani::Environ::FEATURE_PRIORITY_WEIGHTS.frozen?

raise "NOISE_TIER_BY_KEY mismatch" unless Mtaani::Environ::NOISE_TIER_BY_KEY[:standard] == 2
raise "DEFAULT_PRECISION mismatch" unless Mtaani::Environ::DEFAULT_PRECISION == 3
raise "DEFAULT_CACHE_CAPACITY mismatch" unless Mtaani::Environ::DEFAULT_CACHE_CAPACITY == 10
raise "Environ host fallback mismatch" unless env.host == Mtaani::Environ::DEFAULT_HOST

puts "PASS: Mtaani::Environ::Constants loaded, frozen, and accessible via Mtaani::Environ"

