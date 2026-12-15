# frozen_string_literal: true

require "active_record"
require "fileutils"
require_relative "environ"
require_relative "error"
require_relative "../../db/schema"

# **************************************
module Mtaani
# **************************************
  # Manages standalone ActiveRecord::Base SQLite3 connection lifecycle,
  # runtime PRAGMAs, scoped connection borrowing, and thread-safe pool
  # disconnection for atomic swaps.
# **************************************
  module Database
# **************************************

    MEMORY_DB_PATH = ":memory:"

    module_function

    def connect!(db_path: Environ.instance.db_path)
      path = normalize_db_path(db_path)
      FileUtils.mkdir_p(File.dirname(path)) unless path == MEMORY_DB_PATH

      ActiveRecord::Base.establish_connection(
        adapter:  "sqlite3",
        database: path,
        timeout:  Environ::Constants::DB_BUSY_TIMEOUT_MS
      )

      conn = ActiveRecord::Base.connection
      apply_pragmas!(conn)
      verify_rtree!(conn)
      conn
    end

    # Yields an active SQLite3 connection for +db_path+.
    #
    # Reuses the existing pooled connection without disconnecting when already
    # connected to the same database (e.g., under Puma). Opens a temporary
    # connection and disconnects in +ensure+ when called cold (e.g., Rake tasks)
    # or targeting a different database path.
    #
    # @param db_path [String, nil] target database path (defaults to +Environ.instance.db_path+)
    # @param verify_schema [Boolean] run +Schema.verify!+ before yielding when true
    # @yield [ActiveRecord::ConnectionAdapters::AbstractAdapter]
    # @raise [Mtaani::MajorError] if path is blank, file is missing, or schema verification fails
    def with_connection(db_path: nil, verify_schema: false)
      path = normalize_db_path(db_path.nil? ? Environ.instance.db_path : db_path)
      ensure_database_exists!(path)

      reusing = connected? && same_database?(path)
      conn    = reusing ? connection : connect!(db_path: path)
      Schema.verify!(conn) if verify_schema

      yield conn
    rescue StandardError => e
      raise e if e.is_a?(Mtaani::MtaaniError)

      raise Mtaani::MajorError, "Database operation failed for #{path}: #{e.message}"
    ensure
      disconnect! if defined?(reusing) && !reusing
    end

    def disconnect!
      ActiveRecord::Base.connection_pool.disconnect! if ActiveRecord::Base.connected?
    end

    def connected?
      ActiveRecord::Base.connected?
    end

    def connection
      ActiveRecord::Base.connection
    end

    def apply_pragmas!(conn)
      conn.execute("PRAGMA journal_mode = WAL;")
      conn.execute("PRAGMA synchronous = NORMAL;")
      conn.execute("PRAGMA temp_store = MEMORY;")
      conn.execute("PRAGMA foreign_keys = ON;")
    end

    # validate rtree
    def verify_rtree!(conn)
      options = conn.select_values("PRAGMA compile_options;")
      return if options.any? { |opt| opt.include?("RTREE") }

      raise Mtaani::MajorError, "SQLite3 driver lacks required RTREE module support"
    end

    def normalize_db_path(db_path)
      path = db_path.to_s.strip
      raise Mtaani::MajorError, "Database path cannot be empty" if path.empty?

      path
    end

    def ensure_database_exists!(path)
      return if path == MEMORY_DB_PATH || File.exist?(path)

      raise Mtaani::MajorError, "Database file not found: #{path}"
    end

    def same_database?(target_path)
      current = ActiveRecord::Base.connection_db_config.database.to_s
      return current == MEMORY_DB_PATH if target_path == MEMORY_DB_PATH || current == MEMORY_DB_PATH

      File.expand_path(current) == File.expand_path(target_path)
    rescue StandardError
      false
    end

# **************************************
  end   # module
end  # module
