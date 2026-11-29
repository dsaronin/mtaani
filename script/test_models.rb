#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../lib/mtaani/environ"
require_relative "../app/models/application_record"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

# 1. Verify Mtaani::ApplicationRecord is an abstract ActiveRecord::Base subclass
assert(Mtaani::ApplicationRecord < ActiveRecord::Base, "ApplicationRecord inherits from ActiveRecord::Base")
assert(Mtaani::ApplicationRecord.abstract_class?, "ApplicationRecord is marked abstract_class")
puts "PASS [ApplicationRecord]: abstract ActiveRecord::Base superclass verified"
