# frozen_string_literal: true

require "logger"
require "singleton"
require_relative "ansi_color"
require_relative "version"
require_relative "error"

module Mtaani
  class Environ
    include Singleton
    extend AnsiColor

    APP_NAME      = "MTAANI"
    APP_NAME_HEAD = "#{APP_NAME}: "

    DEFAULT_HOST    = "127.0.0.1"
    DEFAULT_PORT    = 9292
    DEFAULT_DB_PATH = "data/geonames.sqlite3"

    attr_reader :app_name, :app_version, :host, :port, :db_path, :initialized_at

    def initialize
      @app_name       = APP_NAME
      @app_version    = Mtaani::VERSION
      @host           = ENV.fetch("MTAANI_HOST", DEFAULT_HOST)
      @port           = Integer(ENV.fetch("MTAANI_PORT", DEFAULT_PORT))
      @db_path        = File.expand_path(ENV.fetch("MTAANI_DB_PATH", DEFAULT_DB_PATH), root_dir)
      @initialized_at = nil
    end

    def setup_work
      @initialized_at = Time.now
      self.class.log_info("#{APP_NAME} v#{@app_version} initialized (#{@host}:#{@port}).")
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
