#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"
require_relative "fixtures/location_data_cases"

env  = Mtaani::Environ.instance
base = "http://#{env.host}:#{env.port}"

def get_locate(base, params)
  uri = URI("#{base}/locate")
  uri.query = URI.encode_www_form(params.transform_keys(&:to_s)) unless params.empty?
  Net::HTTP.get_response(uri)
end

# 1. Verify valid fixture cases over live HTTP GET /locate (200 OK)
LocationDataCases::VALID_CASES.each do |tc|
  res  = get_locate(base, tc[:params])
  code = res.code.to_i
  body = JSON.parse(res.body)

  raise "[#{tc[:label]}] expected 200, got #{code} (#{res.body})" unless code == 200
  raise "[#{tc[:label]}] expected stub key to be absent" if body.key?("stub")
  raise "[#{tc[:label]}] expected matched: false (no-op dataset)" unless body["matched"] == false

  expected_key = tc[:expected][:cache_key]
  raise "[#{tc[:label]}] cache_key: expected #{expected_key.inspect}, got #{body['cache_key'].inspect}" unless body["cache_key"] == expected_key

  expected_fmt = (tc[:expected][:format] || env.parameters.format).to_s
  raise "[#{tc[:label]}] format: expected #{expected_fmt.inspect}, got #{body['format'].inspect}" unless body["format"] == expected_fmt

  location = body["location"]
  raise "[#{tc[:label]}] missing location hash" unless location.is_a?(Hash)

  expected_slots = { "nation" => [], "region" => [], "admins" => [], "local" => [], "features" => [] }

  case expected_fmt
  when "short", "long", "full"
    raise "[#{tc[:label]}] expected empty #{expected_fmt} location keys, got #{location.inspect}" unless location == expected_slots
  when "debug"
    expected_debug = { "class" => "Mtaani::GeoData", "empty" => true, "frozen" => true }.merge(expected_slots)
    raise "[#{tc[:label]}] expected empty debug location keys, got #{location.inspect}" unless location == expected_debug
  end

  puts "PASS [HTTP 200]: #{tc[:label]} -> cache_key=#{body['cache_key']} format=#{body['format']}"
end

# 2. Verify HTTP-applicable invalid fixture cases over live HTTP GET /locate (400 Bad Request)
LocationDataCases::INVALID_CASES.select { |tc| tc[:http] }.each do |tc|
  res  = get_locate(base, tc[:params])
  code = res.code.to_i
  body = JSON.parse(res.body)

  raise "[#{tc[:label]}] expected 400, got #{code} (#{res.body})" unless code == 400
  raise "[#{tc[:label]}] expected error 'bad_request', got #{body['error'].inspect}" unless body["error"] == "bad_request"
  unless body["message"].to_s.include?(tc[:error_match])
    raise "[#{tc[:label]}] expected message matching #{tc[:error_match].inspect}, got #{body['message'].inspect}"
  end

  puts "PASS [HTTP 400]: #{tc[:label]} -> #{body['message']}"
end
