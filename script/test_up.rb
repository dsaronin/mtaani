#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "rack"
require_relative "../config/boot"
require_relative "../app/application"

request = Rack::MockRequest.new(Mtaani::Application)

res  = request.get("/up")
body = JSON.parse(res.body)
raise "Expected 200 from /up, got #{res.status}: #{body}" unless res.status == 200 && body["status"] == "up"
puts "PASS: GET /up -> #{res.status} #{body.to_json}"

res  = request.get("/health")
body = JSON.parse(res.body)
raise "Expected 200 from /health, got #{res.status}: #{body}" unless res.status == 200 && body["app"] == "MTAANI"
puts "PASS: GET /health -> #{res.status} app=#{body['app']} version=#{body['version']} db_exists=#{body['db_exists']}"

res  = request.get("/nonexistent_route")
body = JSON.parse(res.body)
raise "Expected 404 from /nonexistent_route, got #{res.status}: #{body}" unless res.status == 404 && body["error"] == "not_found"
puts "PASS: GET /nonexistent_route -> #{res.status} #{body.to_json}"
