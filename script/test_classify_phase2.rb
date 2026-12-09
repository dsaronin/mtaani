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

# 2. Exhaustive 240-tuple (6 x 8 x 5) reachability verification
assert(Mtaani::Classify.validate_rule_coverage == true, "Expected validate_rule_coverage to return true")

z_count = Mtaani::Environ::GEO_TOKENS[:z_tier].size
j_count = Mtaani::Environ::GEO_TOKENS[:j_horizon].size
x_count = Mtaani::Environ::GEO_TOKENS[:x_profile].size
total_combinations = z_count * j_count * x_count
assert(total_combinations == 240, "Expected 240 token combinations, got #{total_combinations}")

tuple_hits = Hash.new(0)
Mtaani::Environ::GEO_TOKENS[:z_tier].each do |z_tok|
  Mtaani::Environ::GEO_TOKENS[:j_horizon].each do |j_tok|
    Mtaani::Environ::GEO_TOKENS[:x_profile].each do |x_tok|
      tokens = Mtaani::RadarLexTokens.new(z_tier: z_tok, j_horizon: j_tok, x_profile: x_tok)
      edge, path = Mtaani::Classify.traverse_tokens(tokens)
      assert(edge.terminal == true && edge.to == :end, "Expected terminal END rule for #{tokens.inspect}")
      assert(path.first == :start && path.last == :end, "Unexpected path #{path.inspect}")
      assert(Mtaani::Environ::POPULATION_CLASSES.include?(edge.population_class), "Invalid population_class #{edge.population_class}")
      assert(Mtaani::Environ::GEOMETRY_CLASSES.include?(edge.geometry_class), "Invalid geometry_class #{edge.geometry_class}")
      assert([true, false].include?(edge.is_urban), "Expected boolean is_urban on #{tokens.inspect}")
      assert(edge.feature_capture_radius.is_a?(Integer) && edge.feature_capture_radius.positive?, "Expected positive radius on #{tokens.inspect}")
      tuple_hits[[edge.population_class, edge.geometry_class]] += 1
    end
  end
end

assert(tuple_hits.values.sum == 240, "Expected all 240 combinations to terminate")
puts "PASS [Phase 2 Coverage]: all #{total_combinations} (Z, J, X) combinations reach valid END tuples across #{tuple_hits.size} distinct classes"

# 3. Negative compiler & coverage tests
assert_raises(Mtaani::MajorError, "Expected MajorError when rules file is missing") do
  Mtaani::Classify.load_rules("/nonexistent/location_classification_rules.txt")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for wrong column count") do
  Mtaani::Classify.compile_rules("START | Z_NULL | * | * | END | desolate | desolate | false")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for unknown GEO_TOKENS guard") do
  Mtaani::Classify.compile_rules("START | Z_INVALID | * | * | END | desolate | desolate | false | 50")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for unknown POP_CLASS") do
  Mtaani::Classify.compile_rules("START | * | * | * | END | metropolis | core | true | 5")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for unknown GEOM_CLASS") do
  Mtaani::Classify.compile_rules("START | * | * | * | END | metro | canyon | true | 5")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for non-boolean IS_URBAN on END state") do
  Mtaani::Classify.compile_rules("START | * | * | * | END | desolate | desolate | maybe | 50")
end

assert_raises(Mtaani::MajorError, "Expected MajorError for non-dash fields on non-terminal transition") do
  Mtaani::Classify.compile_rules(<<~RULES)
    START | * | * | * | NEXT_STATE | - | - | false | 50
    NEXT_STATE | * | * | * | END | desolate | desolate | false | 50
  RULES
end

assert_raises(Mtaani::MajorError, "Expected MajorError when terminal state END appears in FROM") do
  Mtaani::Classify.compile_rules(<<~RULES)
    START | * | * | * | END | desolate | desolate | false | 50
    END   | * | * | * | END | rural | core | false | 20
  RULES
end

assert_raises(Mtaani::MajorError, "Expected MajorError for dangling non-terminal TO state") do
  Mtaani::Classify.compile_rules("START | * | * | * | MISSING_STATE | - | - | - | -")
end

assert_raises(Mtaani::MajorError, "Expected MajorError on state cycle during validate_rule_coverage") do
  cyclic_rules = Mtaani::Classify.compile_rules(<<~RULES)
    START   | * | * | * | STATE_A | - | - | - | -
    STATE_A | * | * | * | STATE_B | - | - | - | -
    STATE_B | * | * | * | STATE_A | - | - | - | -
  RULES
  Mtaani::Classify.validate_rule_coverage(cyclic_rules)
end

assert_raises(Mtaani::MajorError, "Expected MajorError on incomplete token coverage") do
  incomplete_rules = Mtaani::Classify.compile_rules(<<~RULES)
    START | Z_NULL | * | * | END | desolate | desolate | false | 50
  RULES
  Mtaani::Classify.validate_rule_coverage(incomplete_rules)
end

# Restore default cached rules
Mtaani::Classify.load_rules
puts "PASS [Phase 2 Compiler Guards]: malformed rules, invalid tokens, cycles, and incomplete graphs rejected"
