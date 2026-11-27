#!/usr/bin/env ruby
# frozen_string_literal: true

require "net/http"
require "tempfile"
require "uri"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"

Parameters = Mtaani::Environ::Parameters

# 1. Missing YAML falls back cleanly to Constants::DEFAULT_*
fallback = Parameters.load(yaml_path: "/tmp/mtaani_nonexistent_#{Process.pid}.yml", env: {})
raise "Fallback mismatch" unless fallback == Parameters.from_defaults
puts "PASS: Missing YAML falls back to Constants::DEFAULT_*"

# 2. YAML overrides defaults, and ENV overrides YAML
Tempfile.create(["mtaani_test_", ".yml"]) do |f|
  f.write("precision: 4\nlocal_radius_km: 25.5\nnoise_filter: notable\ninclude_pplx: false\n")
  f.flush

  from_yaml = Parameters.load(yaml_path: f.path, env: {})
  raise "YAML precision mismatch" unless from_yaml.precision == 4
  raise "YAML radius mismatch" unless from_yaml.local_radius_km == 25.5
  raise "YAML noise_filter label mismatch" unless from_yaml.noise_filter == 3
  raise "YAML include_pplx mismatch" unless from_yaml.include_pplx == false
  puts "PASS: YAML overrides Constants::DEFAULT_*"

  from_env = Parameters.load(
    yaml_path: f.path,
    env: { "MTAANI_PRECISION" => "5", "MTAANI_CACHE_CAPACITY" => "42", "MTAANI_GRANULARITY" => "landmark" }
  )
  raise "ENV precision override failed" unless from_env.precision == 5
  raise "ENV cache_capacity override failed" unless from_env.cache_capacity == 42
  raise "ENV granularity override failed" unless from_env.granularity == :landmark
  raise "YAML value not preserved when ENV unset" unless from_env.local_radius_km == 25.5
  puts "PASS: ENV overrides YAML while preserving non-overridden YAML keys"
end

# 3. Invalid values raise Mtaani::MajorError
begin
  Parameters.load(yaml_path: nil, env: { "MTAANI_PRECISION" => "99" })
  raise "Expected Mtaani::MajorError for out-of-range precision"
rescue Mtaani::MajorError
  puts "PASS: Out-of-range parameter rejected with Mtaani::MajorError"
end

# 4. Live HTTP GET /state reflects Environ.instance.parameters
env  = Mtaani::Environ.instance
base = "http://#{env.host}:#{env.port}"
res  = Net::HTTP.get_response(URI("#{base}/state"))
raise "Expected 200 from /state, got #{res.code}" unless res.code.to_i == 200
raise "Live /state mismatch" unless res.body == env.parameters.to_s
puts "PASS: Live GET /state matches loaded Environ parameters"
