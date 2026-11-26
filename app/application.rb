# frozen_string_literal: true

require "json"
require "sinatra/base"
require_relative "../lib/mtaani/environ"

module Mtaani
  class Application < Sinatra::Base
    configure do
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
