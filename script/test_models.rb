#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/database"
require_relative "../db/seeds"
require_relative "../app/models/application_record"
require_relative "../app/models/country"
require_relative "../app/models/admin1_region"
require_relative "../app/models/admin2_division"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

PlaceStub = Data.define(:country_code, :admin1_code, :admin2_code)

# 1. Verify Mtaani::ApplicationRecord is an abstract ActiveRecord::Base subclass
assert(Mtaani::ApplicationRecord < ActiveRecord::Base, "ApplicationRecord inherits from ActiveRecord::Base")
assert(Mtaani::ApplicationRecord.abstract_class?, "ApplicationRecord is marked abstract_class")
puts "PASS [ApplicationRecord]: abstract ActiveRecord::Base superclass verified"

tmp_dir = Dir.mktmpdir("mtaani_models_")
db_path = File.join(tmp_dir, "test_models.sqlite3")

begin
  Mtaani::Database.connect!(db_path: db_path)
  Mtaani::Seeds.load!

  kyburz_stub = PlaceStub.new(country_code: "us", admin1_code: "ca", admin2_code: "017")
  dar_stub    = PlaceStub.new(country_code: "TZ", admin1_code: "23", admin2_code: "02")
  miss_stub   = PlaceStub.new(country_code: "ZZ", admin1_code: "99", admin2_code: "00")

  # 2. Verify Mtaani::Country aspect contract
  assert(
    Mtaani::Country.locate(kyburz_stub) == [Mtaani::GeoPlace.new(name: "United States", code: "US")],
    "Country.locate normalizes and resolves US"
  )
  assert(
    Mtaani::Country.locate(dar_stub) == [Mtaani::GeoPlace.new(name: "Tanzania", code: "TZ")],
    "Country.locate resolves TZ"
  )
  assert(Mtaani::Country.locate(miss_stub) == [], "Country.locate returns [] on unknown country")
  assert(Mtaani::Country.locate(nil) == [], "Country.locate returns [] for nil")
  puts "PASS [Country]: aspect contract verified"

  # 3. Verify Mtaani::Admin1Region aspect contract
  assert(
    Mtaani::Admin1Region.locate(kyburz_stub) == [Mtaani::GeoPlace.new(name: "California", code: "US.CA")],
    "Admin1Region.locate normalizes and resolves US.CA"
  )
  assert(
    Mtaani::Admin1Region.locate(dar_stub) == [Mtaani::GeoPlace.new(name: "Dar es Salaam Region", code: "TZ.23")],
    "Admin1Region.locate resolves TZ.23"
  )
  assert(Mtaani::Admin1Region.locate(miss_stub) == [], "Admin1Region.locate returns [] on unknown region")
  assert(Mtaani::Admin1Region.locate(nil) == [], "Admin1Region.locate returns [] for nil")
  puts "PASS [Admin1Region]: aspect contract verified"

  # 4. Verify Mtaani::Admin2Division aspect contract
  assert(
    Mtaani::Admin2Division.locate(kyburz_stub) == [Mtaani::GeoPlace.new(name: "El Dorado County", code: "US.CA.017")],
    "Admin2Division.locate normalizes and resolves US.CA.017"
  )
  assert(
    Mtaani::Admin2Division.locate(dar_stub) == [Mtaani::GeoPlace.new(name: "Kinondoni", code: "TZ.23.02")],
    "Admin2Division.locate resolves TZ.23.02"
  )
  assert(Mtaani::Admin2Division.locate(miss_stub) == [], "Admin2Division.locate returns [] on unknown division")
  assert(Mtaani::Admin2Division.locate(nil) == [], "Admin2Division.locate returns [] for nil")
  puts "PASS [Admin2Division]: aspect contract verified"
ensure
  Mtaani::Database.disconnect!
  FileUtils.rm_rf(tmp_dir)
end
