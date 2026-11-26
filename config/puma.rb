# frozen_string_literal: true

require_relative "boot"

host = ENV.fetch("MTAANI_HOST", "127.0.0.1")
port = Integer(ENV.fetch("MTAANI_PORT", "9292"))

bind "tcp://#{host}:#{port}"
environment ENV.fetch("RACK_ENV", "development")
rackup File.expand_path("../config.ru", __dir__)
