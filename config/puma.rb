# frozen_string_literal: true

require_relative "boot"
require_relative "../lib/mtaani/environ"

env_cfg = Mtaani::Environ.instance

bind "tcp://#{env_cfg.host}:#{env_cfg.port}"
environment env_cfg.rack_env
rackup File.expand_path("../config.ru", __dir__)
