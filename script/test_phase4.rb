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
  raise "[#{tc[:label]}] expected stub: true" unless body["stub"] == true
  raise "[#{tc[:label]}] expected matched: false" unless body["matched"] == false

  query = body["query"]
  raise "[#{tc[:label]}] missing query payload" unless query.is_a?(Hash)

  tc[:expected].each do |attr, expected_val|
    if attr == :cache_key
      actual_val = body["cache_key"]
      raise "[#{tc[:label]}] cache_key: expected #{expected_val.inspect}, got #{actual_val.inspect}" unless actual_val == expected_val
    else
      expected_json_val = expected_val.is_a?(Symbol) ? expected_val.to_s : expected_val
      actual_val        = query[attr.to_s]
      raise "[#{tc[:label]}] query.#{attr}: expected #{expected_json_val.inspect}, got #{actual_val.inspect}" unless actual_val == expected_json_val
    end
  end

  puts "PASS [HTTP 200]: #{tc[:label]} -> cache_key=#{body['cache_key']}"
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
