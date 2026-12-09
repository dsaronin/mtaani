#!/usr/bin/env ruby
# frozen_string_literal: true

require "net/http"
require "uri"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"

env    = Mtaani::Environ.instance
params = env.parameters

raise "Parameters must be frozen Data value object" unless params.frozen? && params.is_a?(Data)
raise "Parameters#to_h mismatch" unless params.to_h[:precision] == Mtaani::Environ::DEFAULT_PRECISION
raise "Parameters#to_s missing header" unless params.to_s.include?("MTAANI Runtime Parameters")
raise "Parameters#to_s missing format line" unless params.to_s.include?("format:              short")
puts "PASS: Static Parameters value object verified (#to_h and #to_s)"

base = "http://#{env.host}:#{env.port}"
res  = Net::HTTP.get_response(URI("#{base}/state"))
raise "Expected 200 from /state, got #{res.code}" unless res.code.to_i == 200
raise "Expected text/plain from /state, got #{res['Content-Type']}" unless res["Content-Type"]&.start_with?("text/plain")
raise "HTTP /state body mismatch" unless res.body == params.to_s
puts "PASS: GET /state -> 200 text/plain"
