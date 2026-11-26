# frozen_string_literal: true

ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__)

require "bundler/setup"

custom_env = ENV["MTAANI_ENV_FILE"].to_s.strip
env_file   = custom_env.empty? ? File.expand_path("../.env", __dir__) : File.expand_path(custom_env)

if File.exist?(env_file)
  File.foreach(env_file) do |line|
    line = line.strip
    next if line.empty? || line.start_with?("#")
    key, val = line.split("=", 2)
    next unless key && val
    ENV[key.strip] ||= val.strip.gsub(/\A["']|["']\z/, "")
  end
end
