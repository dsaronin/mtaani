#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"

env  = Mtaani::Environ.instance
base = "http://#{env.host}:#{env.port}"

# 1. Unit check on Environ#db_exists? and Environ#to_h
raise "Expected db_exists? to be true for seeded database" unless env.db_exists?

health_hash = env.to_h
raise "Environ#to_h missing status" unless health_hash[:status] == "ok"
raise "Environ#to_h missing parameters" unless health_hash[:parameters] == env.parameters.to_h
puts "PASS: Environ#db_exists? and Environ#to_h verified"

# 2. Live HTTP check on GET /health
res  = Net::HTTP.get_response(URI("#{base}/health"))
code = res.code.to_i
body = JSON.parse(res.body)

raise "Expected 200 from /health, got #{code}" unless code == 200
raise "Expected status 'ok', got #{body['status']}" unless body["status"] == "ok"
raise "Expected app 'MTAANI', got #{body['app']}" unless body["app"] == "MTAANI"
raise "Expected db_exists true, got #{body['db_exists']}" unless body["db_exists"] == true
raise "Expected parameters hash in /health" unless body["parameters"].is_a?(Hash) && body["parameters"]["precision"] == env.parameters.precision
puts "PASS: GET /health -> 200 JSON with Environ state and parameters"

# 3. Live HTTP check on GET /state
state_res = Net::HTTP.get_response(URI("#{base}/state"))
raise "Expected 200 from /state, got #{state_res.code}" unless state_res.code.to_i == 200
raise "Expected /state to match env.parameters.to_s" unless state_res.body == env.parameters.to_s
puts "PASS: GET /state -> 200 text/plain"
