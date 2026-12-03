# frozen_string_literal: true

require_relative "../../lib/mtaani/environ"
require_relative "../../lib/mtaani/error"

# **************************************
module Mtaani
  class Importer
# **************************************
    # Executes Pass 1 frequency analysis over GeoNames place TSV files,
    # derives a per-feature-class Pareto whitelist unioned with curated
    # seed and subtype-weight keys, and evaluates Pass 2 row admission.
    #
    # Class Parameters:
    # - +file_paths+ [Array<String>] local paths to unpacked GeoNames +<CC>.txt+ TSV files.
# **************************************
    class ParetoWhitelist
# **************************************

      PERCENT_SCALE = 100.0

      attr_reader :file_paths, :frequencies, :whitelist

# **************************************
      # Formats a canonical +"<feature_class>.<feature_code>"+ lookup key.
      #
      # @param feature_class [String] GeoNames feature class
      # @param feature_code [String] GeoNames feature code
      # @return [String] canonical composite key
# **************************************
      def self.feature_key(feature_class, feature_code)
        "#{feature_class}.#{feature_code}"
      end

# **************************************
      # Counts non-empty comma-separated entries in GeoNames +alternatenames+.
      #
      # @param raw_alt_names [String, nil] raw TSV alternate names field
      # @return [Integer] count of alternate names
# **************************************
      def self.count_popularity(raw_alt_names)
        str = raw_alt_names.to_s.strip
        return 0 if str.empty?

        str.split(",").count { |entry| !entry.strip.empty? }
      end

# **************************************
      # Initializes a whitelist builder and Pass 2 admission gate.
      #
      # @param file_paths [Array<String>] unpacked GeoNames place TSV paths
# **************************************
      def initialize(file_paths:)
        @file_paths            = Array(file_paths)
        @frequencies           = Hash.new(0)
        @whitelist             = {}
        @pareto_derived_count  = 0
        @total_lines_scanned   = 0
        @mapped_lines_scanned  = 0
        @admitted_by_whitelist = 0
        @admitted_by_popularity = 0
        @rejected_count        = 0
      end

# **************************************
      # Runs Pass 1 frequency scanning and builds the derived whitelist hash.
      #
      # @return [Mtaani::Importer::ParetoWhitelist] self
# **************************************
      def build!
        scan_frequencies
        derive_whitelist
        self
      end

# **************************************
      # Evaluates whether a Pass 2 TSV row is admitted into +places+.
      #
      # @param n_key [String] canonical +"<feature_class>.<feature_code>"+ key
      # @param feature_class [String] normalized GeoNames feature class
      # @param popularity_count [Integer] alternate-name count for the row
      # @return [Boolean] true if row is admitted
# **************************************
      def admit?(n_key, feature_class, popularity_count)
        if @whitelist[n_key]
          @admitted_by_whitelist += 1
          return true
        end

        if popular_mapped_row?(feature_class, popularity_count)
          @admitted_by_popularity += 1
          return true
        end

        @rejected_count += 1
        false
      end

# **************************************
      # Returns sorted admitted whitelist codes for persistence into +pareto_whitelist+.
      #
      # @return [Array<String>] sorted +"<feature_class>.<feature_code>"+ keys
# **************************************
      def codes
        @whitelist.keys.sort
      end

# **************************************
      # Returns Pass 1 and Pass 2 instrumentation counters.
      #
      # @return [Hash] scan, whitelist, and admission statistics
# **************************************
      def stats
        {
          total_lines_scanned:    @total_lines_scanned,
          mapped_lines_scanned:   @mapped_lines_scanned,
          distinct_codes:         @frequencies.size,
          distinct_by_class:      distinct_counts_by_class,
          pareto_derived_count:   @pareto_derived_count,
          whitelist_count:        @whitelist.size,
          admitted_by_whitelist:  @admitted_by_whitelist,
          admitted_by_popularity: @admitted_by_popularity,
          rejected_count:         @rejected_count
        }
      end

      private

# **************************************
      # Streams all configured TSV files to populate +@frequencies+.
# **************************************
      def scan_frequencies
        @frequencies.clear
        @total_lines_scanned  = 0
        @mapped_lines_scanned = 0
        @file_paths.each { |path| scan_file(path) }
      end

# **************************************
      # Reads a single GeoNames TSV file line-by-line into +@frequencies+.
# **************************************
      def scan_file(file_path)
        raise Mtaani::MajorError, "TSV file not found: #{file_path}" unless File.exist?(file_path)

        File.foreach(file_path, encoding: "UTF-8") do |line|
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
        cols    = line.split("\t", -1)
        f_class = cols[Environ::GEONAMES_PLACE_COLS[:feature_class]].to_s.strip.upcase
        f_code  = cols[Environ::GEONAMES_PLACE_COLS[:feature_code]].to_s.strip.upcase
        [f_class, f_code]
      end

# **************************************
      # Builds +@whitelist+ from seed codes, subtype weight keys, and per-class Pareto top keys.
# **************************************
      def derive_whitelist
        @whitelist.clear
        add_codes(Environ::Weightings::SEED_WHITELIST_CODES)
        add_codes(Environ::Weightings::SUBTYPE_WEIGHTS.keys)
        add_pareto_codes
      end

# **************************************
      # Marks each code in +code_list+ as admitted in +@whitelist+.
# **************************************
      def add_codes(code_list)
        code_list.each { |code| @whitelist[code] = true }
      end

# **************************************
      # Selects top +PARETO_TOP_PERCENT+ codes per feature class and adds them to +@whitelist+.
# **************************************
      def add_pareto_codes
        selected = group_frequencies_by_class.values.flat_map { |entries| top_pareto_keys(entries) }
        @pareto_derived_count = selected.size
        add_codes(selected)
      end

# **************************************
      # Groups +@frequencies+ entries by leading +<feature_class>+.
# **************************************
      def group_frequencies_by_class
        @frequencies.group_by { |key, _| key.split(".", 2).first }
      end

# **************************************
      # Returns the top +PARETO_TOP_PERCENT+ keys for one feature class, sorted deterministically.
# **************************************
      def top_pareto_keys(entries)
        cutoff = pareto_slice_size(entries.size)
        entries.sort_by { |key, count| [-count, key] }.first(cutoff).map(&:first)
      end

# **************************************
      # Calculates the ceiling slice count for a feature class's distinct keys.
# **************************************
      def pareto_slice_size(total_keys)
        (total_keys * Environ::PARETO_TOP_PERCENT / PERCENT_SCALE).ceil
      end

# **************************************
      # Checks whether +feature_class+ maps to a non-irrelevant structural domain.
# **************************************
      def mapped_class?(feature_class)
        Environ::Weightings.domain_tier_for(feature_class) > 0
      end

# **************************************
      # Checks whether a non-whitelisted row qualifies for admission via popularity.
# **************************************
      def popular_mapped_row?(feature_class, popularity_count)
        mapped_class?(feature_class) && popularity_count.to_i >= Environ::POPULARITY_COUNT_CUTOFF
      end

# **************************************
      # Summarizes distinct Pass 1 code counts per feature class.
# **************************************
      def distinct_counts_by_class
        group_frequencies_by_class.transform_values(&:size).sort.to_h
      end

# **************************************
    end   # class
  end   # class
end  # module
