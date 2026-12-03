# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/error"

# **************************************
module Mtaani
# **************************************
  # Standalone offline utility for scanning GeoNames place TSV files,
  # tallying "<feature_class>.<feature_code>" frequencies across mapped
  # structural domains, and reporting per-class Pareto top slices.
  #
  # Class Parameters:
  # - +file_paths+ [Array<String>, String] local paths to unpacked GeoNames +<CC>.txt+ TSV files.
  # - +top_percent+ [Numeric] percentage slice per feature class (default: +Environ::PARETO_TOP_PERCENT+).
  #
  # Usage:
  #   # 1. Instantiate the analyzer (pure initialization, no file I/O)
  #   pareto = Mtaani::Pareto.new(file_paths: %w[tmp/staging/TZ.txt tmp/staging/US.txt])
  #
  #   # 2. Execute the TSV scan to populate frequencies
  #   pareto.analyze!
  #
  #   # 3. Retrieve summary scan statistics, raw frequencies, or structured top slices
  #   stats       = pareto.stats         # => { total_lines_scanned:, mapped_lines_scanned:, distinct_codes:, distinct_by_class: }
  #   frequencies = pareto.frequencies   # => { "P.PPL" => 173175, "H.STM" => 231687, ... }
  #   breakdown   = pareto.top_by_class  # => { "H" => { total_keys: 77, cutoff: 16, entries: [...] }, ... }
  #
  #   # 4. Print formatted per-class Pareto report (defaults to $stdout, or pass any IO/StringIO)
  #   pareto.report
  #   buffer = StringIO.new
  #   pareto.report(buffer)
# **************************************
  class Pareto
# **************************************

    attr_reader :file_paths, :top_percent, :frequencies

# **************************************
    # Formats a canonical +"<feature_class>.<feature_code>"+ lookup key.
    #
    # @param feature_class [String] GeoNames feature class
    # @param feature_code [String] GeoNames feature code
    # @return [String] canonical composite key
# **************************************
    def self.feature_key(feature_class, feature_code)
      "#{feature_class}#{Environ::FEATURE_KEY_SEPARATOR}#{feature_code}"
    end

# **************************************
    # Initializes a Pareto frequency analyzer over one or more GeoNames TSV files.
    #
    # @param file_paths [Array<String>, String] unpacked GeoNames place TSV paths
    # @param top_percent [Numeric] top percentage slice per feature class
    # @raise [Mtaani::MajorError] if +file_paths+ is empty
# **************************************
    def initialize(file_paths:, top_percent: Environ::PARETO_TOP_PERCENT)
      @file_paths           = normalize_paths(file_paths)
      @top_percent          = top_percent
      @frequencies          = Hash.new(0)
      @total_lines_scanned  = 0
      @mapped_lines_scanned = 0
    end

# **************************************
    # Scans all configured TSV files and populates +@frequencies+.
    #
    # @return [Mtaani::Pareto] self
    # @raise [Mtaani::MajorError] if any configured TSV file is missing
# **************************************
    def analyze!
      reset_counters
      @file_paths.each { |path| scan_file(path) }
      self
    end

# **************************************
    # Groups scanned frequencies by +<feature_class>+, sorts deterministically
    # by descending count then ascending key, and extracts the top Pareto slice.
    #
    # @return [Hash<String, Hash>] keyed by feature class with +:total_keys+, +:cutoff+, and +:entries+
# **************************************
    def top_by_class
      group_frequencies_by_class.sort.each_with_object({}) do |(klass, entries), acc|
        sorted = sort_entries(entries)
        cutoff = pareto_slice_size(sorted.size)
        acc[klass] = {
          total_keys: sorted.size,
          cutoff:     cutoff,
          entries:    sorted.first(cutoff)
        }
      end
    end

# **************************************
    # Writes the formatted per-class Pareto top-slice breakdown to +io+.
    #
    # @param io [IO] output stream (default: +$stdout+)
    # @return [Hash<String, Hash>] structured top-by-class data from {#top_by_class}
# **************************************
    def report(io = $stdout)
      breakdown = top_by_class
      breakdown.each do |klass, meta|
        write_class_section(io, klass, meta)
      end
      breakdown
    end

# **************************************
    # Returns scan summary counters.
    #
    # @return [Hash] line counts and distinct feature key counts
# **************************************
    def stats
      {
        total_lines_scanned:  @total_lines_scanned,
        mapped_lines_scanned: @mapped_lines_scanned,
        distinct_codes:       @frequencies.size,
        distinct_by_class:    distinct_counts_by_class
      }
    end

    private

# **************************************
    # Validates and normalizes +file_paths+ into a non-empty array of strings.
# **************************************
    def normalize_paths(raw_paths)
      paths = Array(raw_paths).map { |path| path.to_s.strip }.reject(&:empty?)
      raise Mtaani::MajorError, "At least one TSV file path is required" if paths.empty?

      paths
    end

# **************************************
    # Resets frequency map and line counters ahead of {#analyze!}.
# **************************************
    def reset_counters
      @frequencies.clear
      @total_lines_scanned  = 0
      @mapped_lines_scanned = 0
    end

# **************************************
    # Streams a single GeoNames TSV file line-by-line into +@frequencies+.
# **************************************
    def scan_file(file_path)
      raise Mtaani::MajorError, "TSV file not found: #{file_path}" unless File.exist?(file_path)

      File.foreach(file_path, encoding: Environ::TSV_ENCODING) do |line|
        tally_line(line)
      end
    end

# **************************************
    # Extracts feature class/code from one TSV line and updates +@frequencies+.
# **************************************
    def tally_line(line)
      line.chomp!
      return if line.empty?

      @total_lines_scanned += 1
      f_class, f_code = extract_feature_pair(line)
      return if f_class.empty? || f_code.empty? || !mapped_class?(f_class)

      @mapped_lines_scanned += 1
      @frequencies[self.class.feature_key(f_class, f_code)] += 1
    end

# **************************************
    # Parses normalized feature_class and feature_code from a raw TSV line.
# **************************************
    def extract_feature_pair(line)
      cols    = line.split(Environ::TSV_FIELD_SEPARATOR, -1)
      f_class = cols[Environ::GEONAMES_PLACE_COLS[:feature_class]].to_s.strip.upcase
      f_code  = cols[Environ::GEONAMES_PLACE_COLS[:feature_code]].to_s.strip.upcase
      [f_class, f_code]
    end

# **************************************
    # Checks whether +feature_class+ maps to a non-irrelevant structural domain.
# **************************************
    def mapped_class?(feature_class)
      Environ::Weightings.domain_tier_for(feature_class) > 0
    end

# **************************************
    # Groups +@frequencies+ entries by leading +<feature_class>+.
# **************************************
    def group_frequencies_by_class
      @frequencies.group_by { |key, _| key.split(Environ::FEATURE_KEY_SEPARATOR, 2).first }
    end

# **************************************
    # Sorts +[key, count]+ pairs by descending count then ascending key.
# **************************************
    def sort_entries(entries)
      entries.sort_by { |key, count| [-count, key] }
    end

# **************************************
    # Calculates the ceiling slice size for a class's distinct key count.
# **************************************
    def pareto_slice_size(total_keys)
      (total_keys * @top_percent / Environ::PERCENT_SCALE).ceil
    end

# **************************************
    # Summarizes distinct scanned code counts per feature class.
# **************************************
    def distinct_counts_by_class
      group_frequencies_by_class.transform_values(&:size).sort.to_h
    end

# **************************************
    # Formats and prints one feature class section to +io+.
# **************************************
    def write_class_section(io, klass, meta)
      io.puts "\n=== Class #{klass} (total keys=#{meta[:total_keys]}, top #{@top_percent}%=#{meta[:cutoff]}) ==="
      meta[:entries].each do |key, count|
        io.printf("  %-#{Environ::PARETO_KEY_PAD}s %#{Environ::PARETO_COUNT_PAD}d\n", key, count)
      end
    end

# **************************************
  end   # class
end  # module
