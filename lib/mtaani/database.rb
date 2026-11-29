# frozen_string_literal: true

require "active_record"
require "fileutils"
require_relative "environ"
require_relative "error"

# **************************************
module Mtaani
# **************************************
  # Manages standalone ActiveRecord::Base SQLite3 connection lifecycle,
  # runtime PRAGMAs, and thread-safe pool disconnection for atomic swaps.
# **************************************
  module Database
# **************************************

    module_function

    def connect!(db_path: Environ.instance.db_path)
      raise Mtaani::MajorError, "Database path cannot be empty" if db_path.nil? || db_path.to_s.strip.empty?

      FileUtils.mkdir_p(File.dirname(db_path)) unless db_path == ":memory:"

      ActiveRecord::Base.establish_connection(
        adapter:  "sqlite3",
        database: db_path,
        timeout:  Environ::Constants::DB_BUSY_TIMEOUT_MS
      )

      conn = ActiveRecord::Base.connection
      apply_pragmas!(conn)
      conn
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

# **************************************
  end   # module
end  # module
