# frozen_string_literal: true

ENV["TZ"] = "America/Los_Angeles"

require_relative "config/boot"
require_relative "lib/mtaani/environ"
require_relative "app/application"

rack_env = Mtaani::Environ.instance.rack_env
ENV["RACK_ENV"]    = rack_env
ENV["SINATRA_ENV"] = rack_env

if rack_env == "development"
  unless system("./pkgcheck.sh")
    abort "Aborting startup: required system packages in Packagefile are missing."
  end
end

Mtaani::Environ.instance.setup_work

run Mtaani::Application
