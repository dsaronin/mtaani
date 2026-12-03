#!/usr/bin/env ruby
# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("..", __dir__))
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

require "stringio"
require "tempfile"
require "app/pareto"

SAMPLE_FILES = %w[
  tmp/staging/TZ.txt
  tmp/staging/US.txt
].freeze

# **************************************
def assert_equal(actual, expected, label)
  return if actual == expected

  abort("FAIL [#{label}]: expected #{expected.inspect}, got #{actual.inspect}")
end

# **************************************
def assert_true(condition, label)
  return if condition

  abort("FAIL [#{label}]: expected truthy condition")
end

# **************************************
def build_tsv_row(geonameid:, name:, f_class:, f_code:)
  cols = Array.new(Mtaani::Environ::GEONAMES_PLACE_COLS.size, "")
  cols[Mtaani::Environ::GEONAMES_PLACE_COLS[:geoname_id]]    = geonameid.to_s
  cols[Mtaani::Environ::GEONAMES_PLACE_COLS[:name]]          = name
  cols[Mtaani::Environ::GEONAMES_PLACE_COLS[:feature_class]] = f_class
  cols[Mtaani::Environ::GEONAMES_PLACE_COLS[:feature_code]]  = f_code
  cols.join(Mtaani::Environ::TSV_FIELD_SEPARATOR)
end

# **************************************
def run_fixture_tests
  Tempfile.create(%w[pareto_fixture .tsv]) do |tmp|
    rows = [
      build_tsv_row(geonameid: 1, name: "City A",     f_class: "P", f_code: "PPL"),
      build_tsv_row(geonameid: 2, name: "City B",     f_class: "P", f_code: "PPL"),
      build_tsv_row(geonameid: 3, name: "Suburb C",   f_class: "P", f_code: "PPLX"),
      build_tsv_row(geonameid: 4, name: "Peak D",     f_class: "T", f_code: "PK"),
      build_tsv_row(geonameid: 5, name: "Volcano E",  f_class: "T", f_code: "VLC"),
      build_tsv_row(geonameid: 6, name: "Hill F",     f_class: "T", f_code: "HLL"),
      build_tsv_row(geonameid: 7, name: "Unmapped Z", f_class: "Z", f_code: "NONE")
    ]
    tmp.write("#{rows.join("\n")}\n")
    tmp.flush

    pareto = Mtaani::Pareto.new(file_paths: [tmp.path])
    assert_equal(pareto.frequencies.size, 0, "pure initialize performs no scan")

    pareto.analyze!
    stats = pareto.stats
    assert_equal(stats[:total_lines_scanned],  7, "total_lines_scanned")
    assert_equal(stats[:mapped_lines_scanned], 6, "mapped_lines_scanned excludes unmapped class Z")
    assert_equal(stats[:distinct_codes],       5, "distinct_codes")
    assert_equal(pareto.frequencies["P.PPL"],  2, "P.PPL tally")

    breakdown = pareto.top_by_class
    assert_equal(breakdown["P"][:total_keys], 2, "Class P total_keys")
    assert_equal(breakdown["P"][:cutoff],     1, "Class P ceiling top 20% cutoff")
    assert_equal(breakdown["P"][:entries],    [["P.PPL", 2]], "Class P top entry")

    assert_equal(breakdown["T"][:total_keys], 3, "Class T total_keys")
    assert_equal(breakdown["T"][:cutoff],     1, "Class T ceiling top 20% cutoff")
    assert_equal(breakdown["T"][:entries],    [["T.HLL", 1]], "Class T tie-break alphabetical")

    buffer = StringIO.new
    pareto.report(buffer)
    assert_true(buffer.string.include?("=== Class P (total keys=2, top 20.0%=1) ==="), "report header")
    assert_true(buffer.string.include?("P.PPL"), "report entry")
  end

  puts "PASS: Deterministic fixture tests verified."
end

# **************************************
def run_staging_report
  missing = SAMPLE_FILES.reject { |path| File.exist?(path) }
  unless missing.empty?
    puts "SKIP: Missing staging files (#{missing.join(', ')})"
    return
  end

  pareto = Mtaani::Pareto.new(file_paths: SAMPLE_FILES)
  pareto.analyze!

  stats = pareto.stats
  puts "\n=== STAGING SCAN SUMMARY ==="
  puts "Total lines scanned   : #{stats[:total_lines_scanned]}"
  puts "Mapped domain lines   : #{stats[:mapped_lines_scanned]}"
  puts "Distinct feature keys : #{stats[:distinct_codes]}"
  puts "Distinct keys / class : #{stats[:distinct_by_class].inspect}"

  pareto.report
end

# **************************************
run_fixture_tests
run_staging_report
