# frozen_string_literal: true

require "fileutils"
require "securerandom"

VERSION_FILE = "lib/mtaani/version.rb"

desc "Displays the current version"
task :version do
  current_version = File.read(VERSION_FILE).match(/VERSION = "(\d+\.\d+)"/)[1]
  puts "Current MTAANI Version: #{current_version}"
end

desc "Increments the major version number and resets minor to 0"
task :bump_major do
  current_version = File.read(VERSION_FILE).match(/VERSION = "(\d+\.\d+)"/)[1]
  major, _minor = current_version.split(".").map(&:to_i)
  new_version = "#{major + 1}.0"

  content = File.read(VERSION_FILE)
  new_content = content.gsub(/VERSION = "\d+\.\d+"/, "VERSION = \"#{new_version}\"")
  File.write(VERSION_FILE, new_content)

  puts "Version bumped from #{current_version} to #{new_version}"
end

desc "Increments the minor version number"
task :bump_minor do
  current_version = File.read(VERSION_FILE).match(/VERSION = "(\d+\.\d+)"/)[1]
  major, minor = current_version.split(".").map(&:to_i)
  new_version = "#{major}.#{minor + 1}"

  content = File.read(VERSION_FILE)
  new_content = content.gsub(/VERSION = "\d+\.\d+"/, "VERSION = \"#{new_version}\"")
  File.write(VERSION_FILE, new_content)

  puts "Version bumped from #{current_version} to #{new_version}"
end

desc "Commits to repository with version and custom message"
task :release, [:msg] do |_t, args|
  version = File.read(VERSION_FILE).match(/VERSION = "(\d+\.\d+)"/)[1]
  commit_message = "v#{version}"
  commit_message += " - #{args[:msg]}" if args[:msg] && !args[:msg].empty?

  system("git add .")
  system("git commit -m '#{commit_message}'")
  puts "Git commit for version #{version}"
end

desc "Generate secret string"
task :gensecret do
  puts "Generated Secret String: #{SecureRandom.hex(64)}"
end

desc "Checks for system package dependencies using pkgcheck.sh"
task :packages do
  unless system("./pkgcheck.sh")
    abort "Dependency check failed."
  end
end

namespace :db do

  desc "Ingest GeoNames datasets into SQLite (e.g., rake 'db:ingest[US,TZ]')"
  task :ingest, [:datasets] do |_t, args|
    raw_inputs = [args[:datasets], *args.extras].compact
    datasets   = raw_inputs.flat_map { |entry| entry.to_s.split(/[\s,]+/) }
                           .map(&:strip)
                           .reject(&:empty?)

    abort "Usage: rake 'db:ingest[US,TZ]' (at least one dataset code required)" if datasets.empty?

    require_relative "config/boot"
    require_relative "app/importer"

    force   = %w[1 true yes].include?(ENV["FORCE"].to_s.strip.downcase)
    summary = Mtaani::Importer.new(datasets: datasets, force: force).run

    puts "MTAANI Ingestion Summary:"
    puts "  Datasets:      #{summary[:datasets].join(', ')}"
    puts "  Target DB:     #{summary[:target_db_path]}"
    puts "  Elapsed:       #{summary[:elapsed_seconds]}s"
    summary[:counts].each do |table, count|
      puts format("  %-14s %d", "#{table}:", count)
    end
  end

  desc "Verify SQLite GeoNames database schema, spatial parity, and anchors (e.g., rake db:verify)"
  task :verify, [:db_path] do |_t, args|
    require_relative "config/boot"
    require_relative "app/db_verifier"

    db_path = args[:db_path].to_s.strip
    verifier = db_path.empty? ? Mtaani::DbVerifier.new : Mtaani::DbVerifier.new(db_path: db_path)
    report   = verifier.verify!

    puts "MTAANI Database Verification:"
    puts "  DB Path:          #{report[:db_path]} (#{report[:size_mb]} MB)"
    puts "  Verified:         #{report[:verified]}"
    report[:counts].each do |table, count|
      puts format("  %-18s %d", "#{table}:", count)
    end
    puts "  orphan_rtree_ids: #{report[:orphan_rtree_ids]}"

    puts "\n  Country / Domain Breakdown:"
    report[:domain_breakdown].each do |row|
      puts format(
        "    %-4s domain=%d  count=%-8d with_elevation=%-8d with_alt_names=%d",
        row["country_code"], row["domain"], row["count"], row["with_elevation"], row["with_alt_names"]
      )
    end

    anchors = report[:anchor_checks]
    puts "\n  Anchor Join Coverage (of #{anchors[:total_places]} places):"
    puts "    countries:      #{anchors[:matched_country]}"
    puts "    admin1_regions: #{anchors[:matched_admin1]}"
    puts "    admin2_divisions: #{anchors[:matched_admin2]}"
    puts "    feature_codes:  #{anchors[:matched_feature_code]}"
  rescue Mtaani::MajorError => e
    abort e.message
  end

end   # namespace
