# frozen_string_literal: true

ENV["TZ"] = "America/Los_Angeles"

require_relative "config/boot"
require_relative "lib/mtaani/environ"
require_relative "app/application"

ENV["SINATRA_ENV"] ||= "development"
ENV["RACK_ENV"]    ||= "development"

if ENV["SINATRA_ENV"] == "development"
  unless system("./pkgcheck.sh")
    abort "Aborting startup: required system packages in Packagefile are missing."
  end
end

Mtaani::Environ.instance.setup_work

run Mtaani::Application
