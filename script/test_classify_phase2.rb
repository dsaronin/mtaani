#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../config/boot"
require_relative "../app/classify"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

# 1. Load production rules from config/location_classification_rules.txt
loaded_rules = Mtaani::Classify.load_rules
assert(loaded_rules.frozen?, "Expected loaded rules array to be frozen")
assert(loaded_rules.all? { |r| r.is_a?(Mtaani::StateTransitionRule) && r.frozen? }, "Expected frozen StateTransitionRule objects")
assert(Mtaani::Classify.rules.equal?(loaded_rules), "Expected Mtaani::Classify.rules to return cached frozen rules")
puts "PASS [Phase 2 Loader]: compiled #{loaded_rules.size} frozen StateTransitionRule entries"

# 2. Exhaustive 280-tuple (7 x 8 x 5) reachability verification
assert(Mtaani::Classify.validate_rule_coverage == true, "Expected validate_rule_coverage to return true")

z_count = Mtaani::Environ::GEO_TOKENS[:z_tier].size
j_count = Mtaani::Environ::GEO_TOKENS[:j_horizon].size
x_count = Mtaani::Environ::GEO_TOKENS[:x_profile].size
total_combinations = z_count * j_count * x_count
assert(total_combinations == 280, "Expected 280 token combinations, got #{total_combinations}")

terminal_hits = Hash.new(0)
Mtaani::Environ::GEO_TOKENS[:z_tier].each do |z_tok|
  Mtaani::Environ::GEO_TOKENS[:j_horizon].each do |j_tok|
    Mtaani::Environ::GEO_TOKENS[:x_profile].each do |x_tok|
      tokens = Mtaani::RadarLexTokens.new(z_tier: z_tok, j_horizon: j_tok, x_profile: x_tok)
      edge, path = Mtaani::Classify.traverse_tokens(tokens)
      assert(edge.terminal == true, "Expected terminal rule for #{tokens.inspect}")
      assert(path.first == :start && path.last == edge.to, "Unexpected path #{path.inspect}")
      assert([true, false].include?(edge.is_urban), "Expected boolean is_urban on #{edge.to}")
      assert(edge.feature_capture_radius.is_a?(Integer) && edge.feature_capture_radius.positive?, "Expected positive radius on #{edge.to}")
      terminal_hits[edge.to] += 1
    end
  end
end

assert(terminal_hits.values.sum == 280, "Expected all 280 combinations to terminate")
puts "PASS [Phase 2 Coverage]: all #{total_combinations} (Z, J, X) combinations reach valid END: states across #{terminal_hits.size} regimes"

# 3. Negative compiler & coverage tests
assert_raises(Mtaani::MajorError, "Expected MajorError when rules file is missing") do
  Mtaani::Classify.load_rules("/nonexistent/location_classification_rules.txt")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for wrong column count") do
  Mtaani::Classify.compile_rules("START | Z_NULL | * | * | END:DESOLATE | false")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for unknown GEO_TOKENS guard") do
  Mtaani::Classify.compile_rules("START | Z_INVALID | * | * | END:DESOLATE | false | 50")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for non-boolean IS_URBAN on END state") do
  Mtaani::Classify.compile_rules("START | * | * | * | END:DESOLATE | maybe | 50")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for non-dash fields on non-terminal transition") do
  Mtaani::Classify.compile_rules(<<~RULES)
    START | * | * | * | NEXT_STATE | false | 50
    NEXT_STATE | * | * | * | END:DONE | false | 50
  RULES
end

assert_raises(Mtaani::MajorError, "Expected MajorError when terminal state appears in FROM") do
  Mtaani::Classify.compile_rules(<<~RULES)
    START | * | * | * | END:DONE | false | 50
    DONE  | * | * | * | END:OTHER | false | 20
  RULES
end

assert_raises(Mtaani::MajorError, "Expected MajorError for dangling non-terminal TO state") do
  Mtaani::Classify.compile_rules("START | * | * | * | MISSING_STATE | - | -")
end

assert_raises(Mtaani::MajorError, "Expected MajorError on state cycle during validate_rule_coverage") do
  cyclic_rules = Mtaani::Classify.compile_rules(<<~RULES)
    START   | * | * | * | STATE_A | - | -
    STATE_A | * | * | * | STATE_B | - | -
    STATE_B | * | * | * | STATE_A | - | -
  RULES
  Mtaani::Classify.validate_rule_coverage(cyclic_rules)
end

assert_raises(Mtaani::MajorError, "Expected MajorError on incomplete token coverage") do
  incomplete_rules = Mtaani::Classify.compile_rules(<<~RULES)
    START | Z_NULL | * | * | END:DESOLATE | false | 50
  RULES
  Mtaani::Classify.validate_rule_coverage(incomplete_rules)
end

# Restore default cached rules
Mtaani::Classify.load_rules
puts "PASS [Phase 2 Compiler Guards]: malformed rules, invalid tokens, cycles, and incomplete graphs rejected"
