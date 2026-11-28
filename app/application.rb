# frozen_string_literal: true

require "json"
require "sinatra/base"
require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/location_data"
require_relative "find_location"

# ***************************************

module Mtaani
  class Application < Sinatra::Base
# ***************************************

  #  *** configure ***
    configure do
      enable :logging
      set :show_exceptions, false
      set :raise_errors, false
      set :find_location, FindLocation.new
    end

    before do
      content_type :json
    end

  #  *** /up ***
    get "/up" do
      status 200
      { status: "up" }.to_json
    end

  #  *** /health ***
    get "/health" do
      environ = Environ.instance
      status 200
      Environ.instance.to_h.to_json
    end

  #  *** /state ***
    get "/state" do
      content_type :text
      status 200
      Environ.instance.parameters.to_s
    end

  #  *** /locate ***
    get "/locate" do
      target = LocationData.new_from_params(params)
      result = settings.find_location.locate(target)
      status 200
      {
        matched:   result.geo_data.matched?,
        cache_key: result.cache_key,
        format:    result.format,
        location:  result.geo_data.to_h(format: result.format)
      }.to_json
    end

  #  *** not found ***
    not_found do
      status 404
      { error: "not_found" }.to_json
    end

  #  *** error ***
    error Mtaani::MinorError do
      err = env["sinatra.error"]
      status 400
      { error: "bad_request", message: err.message }.to_json
    end

    error do
      err = env["sinatra.error"]
      Environ.log_error("Internal Server Error: #{err&.message}")
      status 500
      { error: "internal_server_error" }.to_json
    end

# ***************************************
  end  # class
end  # module
