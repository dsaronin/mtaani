#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"

env  = Mtaani::Environ.instance
base = "http://#{env.host}:#{env.port}"

def get_json(url)
  res = Net::HTTP.get_response(URI(url))
  [res.code.to_i, JSON.parse(res.body)]
end

code, body = get_json("#{base}/up")
raise "Expected 200 from /up, got #{code}: #{body}" unless code == 200 && body["status"] == "up"
puts "PASS: GET /up -> #{code} #{body.to_json}"

code, body = get_json("#{base}/health")
raise "Expected 200 from /health, got #{code}: #{body}" unless code == 200 && body["status"] == "ok" && body["app"] == "MTAANI"
puts "PASS: GET /health -> #{code} #{body.to_json}"

code, body = get_json("#{base}/locate")
raise "Expected 200 from /locate, got #{code}: #{body}" unless code == 200 && body["matched"] == false && body["stub"] == true
puts "PASS: GET /locate -> #{code} #{body.to_json}"

code, body = get_json("#{base}/nonexistent_route")
raise "Expected 404 from /nonexistent_route, got #{code}: #{body}" unless code == 404 && body["error"] == "not_found"
puts "PASS: GET /nonexistent_route -> #{code} #{body.to_json}"
