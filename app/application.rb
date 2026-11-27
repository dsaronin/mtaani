# frozen_string_literal: true

require "json"
require "sinatra/base"
require_relative "../lib/mtaani/environ"
require_relative "find_location"

module Mtaani
  class Application < Sinatra::Base
    configure do
      enable :logging
      set :show_exceptions, false
      set :raise_errors, false
    end

    before do
      content_type :json
    end

    get "/up" do
      status 200
      { status: "up" }.to_json
    end

    get "/health" do
      environ = Environ.instance
      status 200
      Environ.instance.to_h.to_json
    end

    get "/state" do
      content_type :text
      status 200
      Environ.instance.parameters.to_s
    end

    get "/locate" do
      FindLocation.new.locate(nil)
      status 200
      { matched: false, stub: true }.to_json
    end

    not_found do
      status 404
      { error: "not_found" }.to_json
    end

    error do
      err = env["sinatra.error"]
      Environ.log_error("Internal Server Error: #{err&.message}")
      status 500
      { error: "internal_server_error" }.to_json
    end
  end
end
