# frozen_string_literal: true

require_relative "../lib/mtaani/environ"
require_relative "../lib/mtaani/state_transition_rule"
require_relative "../lib/mtaani/radar_lex_tokens"
require_relative "../lib/mtaani/radar_solution"
require_relative "geopop_radar"

# **************************************
module Mtaani
# **************************************
  # Encapsulates the interpretation of spatial telemetry resulting from
  # {Mtaani::GeopopRadar}. Compiles +config/location_classification_rules.txt+
  # into an immutable finite-state transition table and validates exhaustive
  # token reachability across {Mtaani::Environ::Constants::GEO_TOKENS}.
# **************************************
  module Classify
# **************************************
    CLASSIFICATION_RULES_PATH = Environ::Constants::CLASSIFICATION_RULES_PATH
    GEO_TOKENS                = Environ::Constants::GEO_TOKENS
    POPULATION_CLASSES        = Environ::Constants::POPULATION_CLASSES
    GEOMETRY_CLASSES          = Environ::Constants::GEOMETRY_CLASSES
    Z_POP_BOUNDS              = Environ::Constants::Z_POP_BOUNDS
    LEXER_THRESHOLDS          = Environ::Constants::RADAR_LEXER_THRESHOLDS
    HEX_VERTEX_COUNT          = Environ::Constants::HEX_VERTEX_COUNT
    FULL_CIRCLE_DEG           = Environ::Constants::FULL_CIRCLE_DEG
    PERCENT_SCALE             = Environ::Constants::PERCENT_SCALE

    GUARD_KEYS            = %i[z_tier j_horizon x_profile].freeze
    RULE_COLUMN_COUNT     = 9
    WILDCARD_TOKEN        = "*"
    TOKEN_SEPARATOR       = ","
    COLUMN_SEPARATOR      = "|"
    COMMENT_PATTERN       = /#.*/
    TERMINAL_STATE_NAME   = "END"
    NON_TERMINAL_CELL     = "-"
    BOOLEAN_LITERALS      = %w[true false].freeze
    TRUE_LITERAL          = "true"
    START_STATE           = :start
    HALF_HEX_COUNT        = HEX_VERTEX_COUNT / 2
    OUTWARD_CONE_HALF_DEG = 90.0
    HALF_CIRCLE_DEG       = FULL_CIRCLE_DEG / 2.0
    MIN_EDGE_SECTOR_CNT   = 1
    MAX_EDGE_SECTOR_CNT   = HALF_HEX_COUNT
    IDX_5KM               = 0
    IDX_10KM              = 1
    IDX_20KM              = 2

    class << self

# **************************************
      # Returns the compiled, frozen array of {Mtaani::StateTransitionRule}
      # objects, lazy-loading from +CLASSIFICATION_RULES_PATH+ when unset.
      #
      # @return [Array<Mtaani::StateTransitionRule>]
# **************************************
      def rules
        @rules ||= load_rules
      end

# **************************************
      # Reads +path+, compiles and validates all state-transition rules, and
      # stores the resulting frozen rule table on {Mtaani::Classify}.
      #
      # @param path [String] path to pipe-delimited rules file
      # @return [Array<Mtaani::StateTransitionRule>]
      # @raise [Mtaani::MajorError] if the file is missing or contains invalid rules
# **************************************
      def load_rules(path = CLASSIFICATION_RULES_PATH)
        raise Mtaani::MajorError, "Classification rules file not found: #{path}" unless File.exist?(path)

        @rules = compile_rules(File.read(path))
      end

# **************************************
      # Compiles raw pipe-delimited rule text into frozen {Mtaani::StateTransitionRule}
      # objects and validates graph integrity.
      #
      # @param raw_text [String] raw rule table contents
      # @return [Array<Mtaani::StateTransitionRule>]
      # @raise [Mtaani::MajorError] on syntax, token, or terminal-state errors
# **************************************
      def compile_rules(raw_text)
        transitions = raw_text.each_line.with_index(1).filter_map do |line, line_no|
          clean = line.sub(COMMENT_PATTERN, "").strip
          next if clean.empty?

          parse_rule_line(clean, line_no)
        end

        validate_transition_graph!(transitions)
        transitions.freeze
      end

# **************************************
      # Exhaustively traverses +rule_table+ across the full Cartesian product of
      # +GEO_TOKENS+ (+z_tier x j_horizon x x_profile+) to confirm every possible
      # token combination reaches a valid +END+ state from +:start+ without dead
      # ends or cycles.
      #
      # @param rule_table [Array<Mtaani::StateTransitionRule>] compiled rule table
      # @return [Boolean] +true+ when 100% of token tuples terminate cleanly
      # @raise [Mtaani::MajorError] if any tuple stalls, cycles, or lacks a terminal outcome
# **************************************
      def validate_rule_coverage(rule_table = rules)
        z_tokens = GEO_TOKENS.fetch(:z_tier)
        j_tokens = GEO_TOKENS.fetch(:j_horizon)
        x_tokens = GEO_TOKENS.fetch(:x_profile)

        z_tokens.each do |z_tok|
          j_tokens.each do |j_tok|
            x_tokens.each do |x_tok|
              tokens = RadarLexTokens.new(z_tier: z_tok, j_horizon: j_tok, x_profile: x_tok)
              traverse_tokens(tokens, rule_table)
            end
          end
        end

        true
      end

# **************************************
      # Walks +rule_table+ from +:start+ for +tokens+ until reaching a terminal
      # +StateTransitionRule+, returning +[terminal_rule, transition_path]+.
      #
      # @param tokens [Mtaani::RadarLexTokens] lexed 3-tuple
      # @param rule_table [Array<Mtaani::StateTransitionRule>] compiled rule table
      # @return [Array<(Mtaani::StateTransitionRule, Array<Symbol>)>]
      # @raise [Mtaani::MajorError] on dead-end state or cycle
# **************************************
      def traverse_tokens(tokens, rule_table = rules)
        state   = START_STATE
        visited = { state => true }
        path    = [state]

        loop do
          edge = rule_table.find do |rule|
            rule.from == state && rule.guards.all? { |key, allowed| allowed.include?(tokens.public_send(key)) }
          end

          raise Mtaani::MajorError, "Unhandled FSM state #{state.inspect} for #{tokens.inspect}" unless edge

          path << edge.to
          return [edge, path.freeze] if edge.terminal

          raise Mtaani::MajorError, "Cycle detected at state #{edge.to.inspect} for #{tokens.inspect}" if visited[edge.to]

          visited[edge.to] = true
          state = edge.to
        end
      end

# **************************************
      # Classifies a {Mtaani::GeoTag} or precomputed {Mtaani::GeopopRadar}
      # through the compiled FSM transition table and emits an immutable
      # {Mtaani::RadarSolution}. Attaches +center_lens.arrow+ only when
      # +is_urban+ is +true+.
      #
      # @param target [Mtaani::GeoTag, Mtaani::GeopopRadar] coordinate or radar readout
      # @param probe [#pop_spatial, #spot_counts_within] spatial probe (used when +target+ is a GeoTag)
      # @param rule_table [Array<Mtaani::StateTransitionRule>] compiled FSM rules
      # @return [Mtaani::RadarSolution]
      # @raise [Mtaani::MinorError] if +target+ is neither a {Mtaani::GeoTag} nor a {Mtaani::GeopopRadar}
# **************************************
      def geo_classify(target, probe: Mtaani::GeoProbe.new, rule_table: rules)
        radar = resolve_radar(target, probe)
        tokens = lex_radar(radar)
        terminal_rule, path = traverse_tokens(tokens, rule_table)
        pop_class = resolve_population_class(terminal_rule, radar)
        arrow = terminal_rule.is_urban ? radar.center_lens.arrow : nil

        RadarSolution.new(
          population_class:       pop_class,
          geometry_class:         terminal_rule.geometry_class,
          is_urban:               terminal_rule.is_urban,
          feature_capture_radius: terminal_rule.feature_capture_radius,
          gravity_arrow:          arrow,
          radar_lex_tokens:       tokens,
          transition_path:        path
        ).freeze
      end

# **************************************
      # Distills a {Mtaani::GeopopRadar} reading into an immutable 3-tuple
      # {Mtaani::RadarLexTokens} (+z_tier+, +j_horizon+, +x_profile+).
      #
      # @param radar [Mtaani::GeopopRadar] empirical 7-lens spatial readout
      # @return [Mtaani::RadarLexTokens]
      # @raise [Mtaani::MinorError] if +radar+ is not a {Mtaani::GeopopRadar}
# **************************************
      def lex_radar(radar)
        unless radar.is_a?(Mtaani::GeopopRadar)
          raise Mtaani::MinorError, "radar must be a Mtaani::GeopopRadar (got #{radar.class})"
        end

        RadarLexTokens.new(
          z_tier:    classify_z(radar.envelope_pop),
          j_horizon: classify_j(radar.hex_lenses, radar.center_lens),
          x_profile: classify_x(radar.center_lens)
        ).freeze
      end

      private

# **************************************
      # Accepts an existing {Mtaani::GeopopRadar} or constructs one from a
      # {Mtaani::GeoTag} using +probe+.
# **************************************
      def resolve_radar(target, probe)
        return target if target.is_a?(Mtaani::GeopopRadar)
        return Mtaani::GeopopRadar.new(target, probe: probe) if target.is_a?(Mtaani::GeoTag)

        raise Mtaani::MinorError, "target must be a Mtaani::GeoTag or Mtaani::GeopopRadar (got #{target.class})"
      end

# **************************************
      # Refines urban macro-basin scale (:town, :city, :metro) to :village when
      # the local 10 km settlement peephole holds 5,000..<100,000 residents
      # embedded inside a larger corridor or fringe (e.g., Orinda, Springfield).
# **************************************
      def resolve_population_class(terminal_rule, radar)
        base = terminal_rule.population_class
        return base unless terminal_rule.is_urban
        return base unless %i[town city metro].include?(base)

        local_pop10 = radar.center_lens.pops[IDX_10KM]
        min_village = LEXER_THRESHOLDS[:x_village_min_pop]
        max_village = Z_POP_BOUNDS.fetch(:z_rural).end
        return :village if local_pop10 >= min_village && local_pop10 < max_village &&
                           %i[corridor fringe].include?(terminal_rule.geometry_class)

        base
      end

# **************************************
      # Maps 60 km macro envelope population onto +GEO_TOKENS[:z_tier]+ using
      # strict upper bounds in +Z_POP_BOUNDS+.
# **************************************
      def classify_z(envelope_pop)
        Z_POP_BOUNDS.each do |tier, range|
          return tier if range.cover?(envelope_pop)
        end

        :z_metro
      end

# **************************************
      # Maps the 6 hexagonal J lenses (@20) and center X lens onto
      # +GEO_TOKENS[:j_horizon]+ in strict top-down precedence:
      # +j_null > j_sparse > j_linear > j_sheet > j_outward > j_edge_in > j_edge_out > j_central+.
# **************************************
      def classify_j(hex_lenses, center_lens)
        j_pops_20 = hex_lenses.map { |lens| lens.pops[IDX_20KM] }
        return :j_null if j_pops_20.all?(&:zero?)

        j_dens_20 = hex_lenses.map { |lens| lens.densities[IDX_20KM] }
        return :j_sparse  if j_dens_20.max < LEXER_THRESHOLDS[:j_sparse_max_dens20]
        return :j_linear  if j_linear?(j_dens_20, center_lens)
        return :j_sheet   if j_expanse?(j_pops_20, j_dens_20, center_lens)
        return :j_outward if j_outward?(hex_lenses, center_lens)

        edge_token = classify_j_edge(j_pops_20, j_dens_20, center_lens)
        return edge_token if edge_token

        :j_central
      end

# **************************************
      # True when all 6 J@20 lenses are non-empty and the 7-lens ensemble
      # (X@20 + J0..J5@20) exhibits holistic density uniformity within
      # +/- j_expanse_band_tolerance of the ensemble mean across at least
      # j_expanse_min_matching_lenses lenses.
# **************************************
      def j_expanse?(j_pops_20, j_dens_20, center_lens)
        return false if j_pops_20.any?(&:zero?)

        x_dens_20 = center_lens.densities[IDX_20KM]
        ensemble  = [x_dens_20, *j_dens_20]
        mean_dens = ensemble.sum / ensemble.size.to_f
        return false if mean_dens < LEXER_THRESHOLDS[:j_expanse_min_mean_dens20]

        tol       = LEXER_THRESHOLDS[:j_expanse_band_tolerance]
        low_band  = mean_dens * (1.0 - tol)
        high_band = mean_dens * (1.0 + tol)
        return false unless x_dens_20.between?(low_band, high_band)

        matching = ensemble.count { |d| d.between?(low_band, high_band) }
        matching >= LEXER_THRESHOLDS[:j_expanse_min_matching_lenses]
      end

# **************************************
      # True when X@20 density >= 25 /km2 and one opposite J axis (J_i, J_{i+3})
      # both have Dens@20 >= 25 /km2 while all 4 flanking J lenses are < 0.25x
      # the primary axis mean density.
# **************************************
      def j_linear?(j_dens_20, center_lens)
        min_dense = LEXER_THRESHOLDS[:j_linear_min_dens20]
        return false if center_lens.densities[IDX_20KM] < min_dense

        flank_ratio = LEXER_THRESHOLDS[:j_linear_flank_ratio]
        (0...HALF_HEX_COUNT).any? do |axis|
          opp     = axis + HALF_HEX_COUNT
          d_a     = j_dens_20[axis]
          d_b     = j_dens_20[opp]
          next false unless d_a >= min_dense && d_b >= min_dense

          flank_cap = ((d_a + d_b) / 2.0) * flank_ratio
          flanks    = j_dens_20.each_with_index.reject { |_, idx| idx == axis || idx == opp }.map(&:first)
          flanks.all? { |d| d < flank_cap }
        end
      end

# **************************************
      # True when X is near empty (Pop@5 == 0, arrow weight <= 2) and at least
      # one populated J lens has a GravityArrow pulling radially outward from X
      # with stronger pull weight than X.
# **************************************
      def j_outward?(hex_lenses, center_lens)
        return false unless center_lens.pops[IDX_5KM].zero?

        x_weight = center_lens.arrow ? center_lens.arrow.weight : 0
        return false unless x_weight <= LEXER_THRESHOLDS[:j_outward_max_x_wt]

        hex_lenses.any? do |lens|
          arrow = lens.arrow
          next false unless arrow && arrow.weight > x_weight

          angular_diff_deg(arrow.bearing_deg, lens.azimuth_deg) <= OUTWARD_CONE_HALF_DEG
        end
      end

# **************************************
      # Evaluates J_EDGE_IN (3..4 contiguous empty J spheres opposite dense
      # populated sectors with X inside the pull) vs J_EDGE_OUT (1..3
      # contiguous heavy J lenses opposite light/empty J with X light/empty).
      # Returns :j_edge_in, :j_edge_out, or nil.
# **************************************
      def classify_j_edge(j_pops_20, j_dens_20, center_lens)
        empty_mask = j_pops_20.map(&:zero?)
        empty_cnt  = empty_mask.count(true)

        x_dens_20 = center_lens.densities[IDX_20KM]
        x_weight  = center_lens.arrow ? center_lens.arrow.weight : 0
        x_in_pull = x_dens_20 >= LEXER_THRESHOLDS[:j_edge_in_min_x_dens20] ||
                    x_weight >= LEXER_THRESHOLDS[:j_edge_in_min_x_wt]

        if x_in_pull &&
           empty_cnt.between?(LEXER_THRESHOLDS[:j_coastal_min_empty_sectors], LEXER_THRESHOLDS[:j_coastal_max_empty_sectors]) &&
           contiguous_ring_mask?(empty_mask)
          return :j_edge_in
        end

        min_dense  = LEXER_THRESHOLDS[:j_edge_min_dens20]
        heavy_mask = j_dens_20.map { |d| d >= min_dense }
        heavy_cnt  = heavy_mask.count(true)

        return :j_edge_out if !x_in_pull &&
                              contiguous_ring_mask?(heavy_mask) &&
                              heavy_cnt.between?(MIN_EDGE_SECTOR_CNT, MAX_EDGE_SECTOR_CNT)

        nil
      end

# **************************************
      # True when all +true+ entries in a circular 6-element boolean ring form a
      # single contiguous arc (exactly one false -> true transition around the ring).
# **************************************
      def contiguous_ring_mask?(mask)
        transitions = 0
        HEX_VERTEX_COUNT.times do |idx|
          prev_val = mask[(idx - 1) % HEX_VERTEX_COUNT]
          curr_val = mask[idx]
          transitions += 1 if !prev_val && curr_val
        end
        transitions == 1
      end

# **************************************
      # Shortest angular separation (0.0..180.0 deg) between two compass bearings.
# **************************************
      def angular_diff_deg(deg_a, deg_b)
        diff = (deg_a - deg_b).abs % FULL_CIRCLE_DEG
        diff > HALF_CIRCLE_DEG ? FULL_CIRCLE_DEG - diff : diff
      end

# **************************************
      # Maps center lens X@5..20 radial profile + 5 km S.* structure count onto
      # +GEO_TOKENS[:x_profile]+ in strict top-down precedence:
      # +x_empty > x_fringe > x_point_core > x_sheet_core > x_sparse+.
# **************************************
      def classify_x(center_lens)
        pop_5, pop_10, _pop_20    = center_lens.pops
        dens_5, dens_10, dens_20  = center_lens.densities
        z_cap_10_pct              = center_lens.z_capture_ratios[IDX_10KM] * PERCENT_SCALE
        s_pos                     = pop_5.zero? && center_lens.spot_count_5km.to_i >= LEXER_THRESHOLDS[:s5_pos_min_count]
        has_village_mass          = pop_10 >= LEXER_THRESHOLDS[:x_village_min_pop]

        if pop_5.zero? && pop_10.zero? && !s_pos
          :x_empty
        elsif pop_5.zero? && !s_pos &&
              (z_cap_10_pct >= LEXER_THRESHOLDS[:x_fringe_min_z_cap_pct] ||
               dens_10 >= LEXER_THRESHOLDS[:x_fringe_min_dens10])
          :x_fringe
        elsif dens_5 >= LEXER_THRESHOLDS[:x_point_min_dens5] &&
              dens_5 > (LEXER_THRESHOLDS[:x_point_taper_ratio] * dens_20)
          :x_point_core
        elsif (has_village_mass && dens_5 >= LEXER_THRESHOLDS[:x_sheet_min_dens5] &&
               dens_5 <= (LEXER_THRESHOLDS[:x_point_taper_ratio] * dens_20)) || s_pos
          :x_sheet_core
        else
          :x_sparse
        end
      end

# **************************************
      # Parses one non-comment rule row into an immutable {Mtaani::StateTransitionRule}.
# **************************************
      def parse_rule_line(line, line_no)
        cols = line.split(COLUMN_SEPARATOR).map(&:strip)
        unless cols.size == RULE_COLUMN_COUNT
          raise Mtaani::MajorError, "Rule line #{line_no}: expected #{RULE_COLUMN_COUNT} columns, got #{cols.size}"
        end

        from_s, z_s, j_s, x_s, to_s, pop_s, geom_s, urban_s, radius_s = cols
        raise Mtaani::MajorError, "Rule line #{line_no}: FROM state must not be blank" if from_s.empty?
        raise Mtaani::MajorError, "Rule line #{line_no}: TO state must not be blank" if to_s.empty?

        guards   = build_guards([z_s, j_s, x_s], line_no)
        terminal = (to_s == TERMINAL_STATE_NAME)

        if terminal
          pop_class, geom_class, is_urban, radius = parse_terminal_fields(pop_s, geom_s, urban_s, radius_s, line_no)
        else
          validate_non_terminal_fields!([pop_s, geom_s, urban_s, radius_s], line_no)
          pop_class  = nil
          geom_class = nil
          is_urban   = nil
          radius     = nil
        end

        StateTransitionRule.new(
          from:                   from_s.downcase.to_sym,
          guards:                 guards.freeze,
          to:                     to_s.downcase.to_sym,
          terminal:               terminal,
          population_class:       pop_class,
          geometry_class:         geom_class,
          is_urban:               is_urban,
          feature_capture_radius: radius
        ).freeze
      end

# **************************************
      # Converts the Z, J, X guard cells into a Symbol-keyed Hash of allowed token Arrays.
# **************************************
      def build_guards(cells, line_no)
        GUARD_KEYS.zip(cells).each_with_object({}) do |(key, cell), acc|
          raise Mtaani::MajorError, "Rule line #{line_no}: blank guard cell for #{key}" if cell.empty?
          next if cell == WILDCARD_TOKEN

          tokens = cell.split(TOKEN_SEPARATOR).map { |tok| tok.strip.downcase.to_sym }
          raise Mtaani::MajorError, "Rule line #{line_no}: empty token list for #{key}" if tokens.any?(&:empty?)

          invalid = tokens - GEO_TOKENS.fetch(key)
          unless invalid.empty?
            raise Mtaani::MajorError, "Rule line #{line_no}: invalid #{key} token(s) #{invalid.inspect}"
          end

          acc[key] = tokens.uniq.freeze
        end
      end

# **************************************
      # Parses and validates +POP_CLASS+, +GEOM_CLASS+, +IS_URBAN+, and +RADIUS+
      # on terminal (+END+) rows.
# **************************************
      def parse_terminal_fields(pop_s, geom_s, urban_s, radius_s, line_no)
        pop_sym  = pop_s.downcase.to_sym
        geom_sym = geom_s.downcase.to_sym

        unless POPULATION_CLASSES.include?(pop_sym)
          raise Mtaani::MajorError, "Rule line #{line_no}: invalid POP_CLASS #{pop_s.inspect}"
        end

        unless GEOMETRY_CLASSES.include?(geom_sym)
          raise Mtaani::MajorError, "Rule line #{line_no}: invalid GEOM_CLASS #{geom_s.inspect}"
        end

        unless BOOLEAN_LITERALS.include?(urban_s)
          raise Mtaani::MajorError, "Rule line #{line_no}: END state requires true/false IS_URBAN (got #{urban_s.inspect})"
        end

        radius = Integer(radius_s, exception: false)
        unless radius && radius.positive?
          raise Mtaani::MajorError, "Rule line #{line_no}: END state requires positive integer RADIUS (got #{radius_s.inspect})"
        end

        [pop_sym, geom_sym, urban_s == TRUE_LITERAL, radius]
      end

# **************************************
      # Validates that non-terminal rows use '-' placeholders for terminal columns.
# **************************************
      def validate_non_terminal_fields!(cells, line_no)
        unless cells.all? { |cell| cell == NON_TERMINAL_CELL }
          raise Mtaani::MajorError,
                "Rule line #{line_no}: non-terminal state must use '#{NON_TERMINAL_CELL}' for POP_CLASS, GEOM_CLASS, IS_URBAN, and RADIUS"
        end
      end

# **************************************
      # Validates global transition-graph invariants across all compiled rules.
# **************************************
      def validate_transition_graph!(transitions)
        raise Mtaani::MajorError, "Classification rule table is empty" if transitions.empty?

        from_states     = transitions.map(&:from).uniq
        terminal_states = transitions.select(&:terminal).map(&:to).uniq
        non_term_tos    = transitions.reject(&:terminal).map(&:to).uniq

        raise Mtaani::MajorError, "Classification rules must define #{START_STATE} transitions" unless from_states.include?(START_STATE)

        overlap = terminal_states & from_states
        raise Mtaani::MajorError, "Terminal states cannot appear in FROM: #{overlap.inspect}" unless overlap.empty?

        dangling = non_term_tos - from_states
        raise Mtaani::MajorError, "Non-terminal TO states lack FROM transitions: #{dangling.inspect}" unless dangling.empty?
      end

    end  # class << self

# **************************************
  end  # module
end  # module
