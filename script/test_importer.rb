#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../config/boot"
require_relative "../app/importer"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

# 1. Default initialization against Environ
importer = Mtaani::Importer.new(datasets: ["US", "TZ"])
assert(importer.datasets == ["US", "TZ"], "Expected datasets ['US', 'TZ'], got #{importer.datasets.inspect}")
assert(importer.staging_dir == Mtaani::Environ.instance.staging_dir, "Expected default staging_dir from Environ")
assert(importer.target_db_path == Mtaani::Environ.instance.db_path, "Expected default target_db_path from Environ")
assert(importer.force == false, "Expected default force == false")
puts "PASS [Importer#initialize]: default attributes match Environ"

# 2. Normalization, deduplication, and case canonicalization
normalized = Mtaani::Importer.new(datasets: [" us, tz ", :US, "allcountries"])
assert(normalized.datasets == ["US", "TZ", "allCountries"], "Got #{normalized.datasets.inspect}")
puts "PASS [Importer.validate_datasets]: normalized and deduplicated mixed inputs"

# 3. Rejection of empty or malformed dataset identifiers
[nil, [], "", "   ", ["USA"], ["12"], ["US", "../bad"], ["all_countries"]].each do |bad_input|
  assert_raises(Mtaani::MajorError, "Expected MajorError for datasets=#{bad_input.inspect}") do
    Mtaani::Importer.new(datasets: bad_input)
  end
end
puts "PASS [Importer.validate_datasets]: rejected empty and malformed dataset codes"

# 4. Rejection of blank paths
assert_raises(Mtaani::MajorError, "Expected MajorError for blank staging_dir") do
  Mtaani::Importer.new(datasets: ["US"], staging_dir: "  ")
end
assert_raises(Mtaani::MajorError, "Expected MajorError for blank target_db_path") do
  Mtaani::Importer.new(datasets: ["US"], target_db_path: "")
end
puts "PASS [Importer#initialize]: rejected blank staging_dir and target_db_path"

# 5. Custom override initialization
custom = Mtaani::Importer.new(
  datasets: "US",
  staging_dir: "/tmp/custom_staging",
  target_db_path: "/tmp/custom.sqlite3",
  force: true
)
assert(custom.datasets == ["US"], "Expected scalar dataset coerced to Array")
assert(custom.staging_dir == "/tmp/custom_staging", "Expected custom staging_dir")
assert(custom.target_db_path == "/tmp/custom.sqlite3", "Expected custom target_db_path")
assert(custom.force == true, "Expected force == true")
puts "PASS [Importer#initialize]: custom attribute overrides applied"


