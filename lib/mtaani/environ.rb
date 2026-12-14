# frozen_string_literal: true

require "logger"
require "singleton"
require_relative "ansi_color"
require "time"
require_relative "version"
require_relative "error"
require_relative "environ/constants"
require_relative "environ/parameters"
require_relative "environ/session_state"

module Mtaani
  class Environ
    include Singleton
    include Constants
    extend AnsiColor

    APP_NAME      = "MTAANI"
    APP_NAME_HEAD = "#{APP_NAME}: "

    attr_reader :app_name, :app_version, :rack_env, :host, :port, :db_path, :staging_dir, :config_path,
                :initialized_at, :parameters, :session_state

    def initialize
      @app_name       = APP_NAME
      @app_version    = VERSION
      @rack_env       = resolve_env(%w[RACK_ENV SINATRA_ENV APP_ENV], "development")
      @host           = resolve_env(%w[MTAANI_HOST BIND_HOST], DEFAULT_HOST)
      @port           = resolve_env(%w[MTAANI_PORT PORT], DEFAULT_PORT.to_s).to_i
      @db_path        = resolve_env(%w[MTAANI_DB_PATH DATABASE_PATH], DEFAULT_DB_PATH)
      @staging_dir    = resolve_env(%w[MTAANI_STAGING_DIR], DEFAULT_STAGING_DIR)
      @config_path    = resolve_env(%w[MTAANI_CONFIG_PATH], DEFAULT_CONFIG_PATH)
      @parameters     = Parameters.load(yaml_path: @config_path, env: ENV)
      @session_state  = SessionState.new(cache_capacity: @parameters.cache_capacity)
      @initialized_at = Time.now.utc
    end

    def db_exists?
      File.exist?(@db_path) && File.size?(@db_path).to_i > 0
    end

    def to_h
      {
        status: "ok",
        app: @app_name,
        version: @app_version,
        initialized_at: @initialized_at.iso8601,
        db_path: @db_path,
        db_exists: db_exists?,
        staging_dir: @staging_dir,
        parameters: @parameters.to_h
      }
    end

    def setup_work
      @initialized_at = Time.now
      if db_exists?
        Database.connect!(db_path: @db_path)
        self.class.log_info("#{APP_NAME} v#{@app_version} [#{@rack_env}] initialized (#{@host}:#{@port}, db=#{@db_path}).")
      else
        self.class.log_warn("#{APP_NAME} v#{@app_version} [#{@rack_env}] initialized without database (#{@db_path} missing).")
      end
    end

    private

    def resolve_env(keys, default)
      keys.each do |key|
        val = ENV[key].to_s.strip
        return val unless val.empty?
      end
      default
    end

    def root_dir
      File.expand_path("../..", __dir__)
    end

    def self.logger
      @logger ||= Logger.new($stderr)
    end

    def self.log_info(msg)
      logger.info(wrap_cyan("#{APP_NAME_HEAD}#{msg}"))
    end

    def self.log_warn(msg)
      logger.warn(wrap_green_bold("#{APP_NAME_HEAD}#{msg}"))
    end

    def self.log_error(msg)
      logger.error(wrap_red_bold("#{APP_NAME_HEAD}#{msg}"))
    end

    def to_s
      "#{APP_NAME} v#{@app_version} [#{@host}:#{@port}]"
    end
  end
end

require_relative "environ/weightings"
require_relative "database"
require_relative "geo_tag"
require_relative "geo_pop"
require_relative "gravity_arrow"
require_relative "radar_lens"
require_relative "radar_lex_tokens"
require_relative "state_transition_rule"
require_relative "radar_solution"
require_relative "geo_place"
require_relative "geo_data"
require_relative "location_data"
require_relative "place_data"
require_relative "found_place"
