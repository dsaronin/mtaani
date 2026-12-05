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

  PROBE_ADMIN_WIDTH = 10
  PROBE_NAME_WIDTH  = PROBE_ADMIN_WIDTH * 2
  PROBE_CODE_WIDTH  = 7
  PROBE_DIST_WIDTH  = 6
  PROBE_ELEV_WIDTH  = 6
  PROBE_POP_WIDTH   = 10

  desc "Probe places within radius_km (default 5) of lat,lon (e.g., rake 'db:probe[37.8086,-122.2564,5]')"
  task :probe, [:lat, :lon, :radius_km] do |_t, args|
    require_relative "config/boot"
    require_relative "app/geo_probe"

    target = Mtaani::GeoTag.new_from_raw(args[:lat], args[:lon])
    rows   = Mtaani::GeoProbe.new.probe(
      target,
      radius_km: args[:radius_km]
    )

    row_fmt = "| %-1s | %-#{PROBE_NAME_WIDTH}s | %#{PROBE_DIST_WIDTH}s | %#{PROBE_ELEV_WIDTH}s | %#{PROBE_POP_WIDTH}s | %-#{PROBE_CODE_WIDTH}s | %-#{PROBE_ADMIN_WIDTH}s | %-#{PROBE_ADMIN_WIDTH}s | %-#{PROBE_ADMIN_WIDTH}s | %-2s |"

    puts format(row_fmt, "", "name", "(km)", "(m)", "pop", "code", "admin3", "admin2", "admin1", "CC")
    puts format(
      "|-%-1s-|-%-#{PROBE_NAME_WIDTH}s-|-%#{PROBE_DIST_WIDTH}s-|-%#{PROBE_ELEV_WIDTH}s-|-%#{PROBE_POP_WIDTH}s-|-%-#{PROBE_CODE_WIDTH}s-|-%-#{PROBE_ADMIN_WIDTH}s-|-%-#{PROBE_ADMIN_WIDTH}s-|-%-#{PROBE_ADMIN_WIDTH}s-|-%-2s-|",
      "-" * 1, "-" * PROBE_NAME_WIDTH, "-" * PROBE_DIST_WIDTH, "-" * PROBE_ELEV_WIDTH,
      "-" * PROBE_POP_WIDTH, "-" * PROBE_CODE_WIDTH, "-" * PROBE_ADMIN_WIDTH,
      "-" * PROBE_ADMIN_WIDTH, "-" * PROBE_ADMIN_WIDTH, "-" * 2
    )

    rows.each do |r|
      flag   = r[:is_admin_subdivision] ? "*" : ""
      name   = r[:name].to_s[0, PROBE_NAME_WIDTH]
      dist   = format("%.2f", r[:dist_km])
      elev   = r[:elev_m].nil? ? "-" : r[:elev_m].to_s
      pop    = r[:pop].to_i.to_s
      code   = r[:code].to_s[0, PROBE_CODE_WIDTH]
      admin3 = (r[:admin3] || "-").to_s[0, PROBE_ADMIN_WIDTH]
      admin2 = (r[:admin2] || "-").to_s[0, PROBE_ADMIN_WIDTH]
      admin1 = (r[:admin1] || "-").to_s[0, PROBE_ADMIN_WIDTH]

      puts format(row_fmt, flag, name, dist, elev, pop, code, admin3, admin2, admin1, r[:country_code])
    end
  rescue Mtaani::MtaaniError => e
    abort e.message
  end

  POPMATRIX_RADIUS_WIDTH = 11
  POPMATRIX_ROWS_WIDTH   = 6
  POPMATRIX_POP_WIDTH    = 12
  POPMATRIX_ANCHOR_WIDTH = 28

  desc "Build cumulative spatial population matrix (5, 10, 20, 60 km) around lat,lon (e.g., rake 'db:popmatrix[37.8086,-122.2564]')"
  task :popmatrix, [:lat, :lon] do |_t, args|
    require_relative "config/boot"
    require_relative "app/geo_probe"

    target = Mtaani::GeoTag.new_from_raw(args[:lat], args[:lon])
    rows   = Mtaani::GeoProbe.new.pop_matrix(target)

    row_fmt = "| %#{POPMATRIX_RADIUS_WIDTH}s | %#{POPMATRIX_ROWS_WIDTH}s | %#{POPMATRIX_POP_WIDTH}s | %#{POPMATRIX_POP_WIDTH}s | %#{POPMATRIX_POP_WIDTH}s | %#{POPMATRIX_POP_WIDTH}s | %-#{POPMATRIX_ANCHOR_WIDTH}s |"

    puts format(row_fmt, "radius (km)", "rows", "total_pop", "P_pop", "A_pop", "max_pop", "max_anchor")
    puts format(
      "|-%#{POPMATRIX_RADIUS_WIDTH}s-|-%#{POPMATRIX_ROWS_WIDTH}s-|-%#{POPMATRIX_POP_WIDTH}s-|-%#{POPMATRIX_POP_WIDTH}s-|-%#{POPMATRIX_POP_WIDTH}s-|-%#{POPMATRIX_POP_WIDTH}s-|-%-#{POPMATRIX_ANCHOR_WIDTH}s-|",
      "-" * POPMATRIX_RADIUS_WIDTH, "-" * POPMATRIX_ROWS_WIDTH, "-" * POPMATRIX_POP_WIDTH,
      "-" * POPMATRIX_POP_WIDTH, "-" * POPMATRIX_POP_WIDTH, "-" * POPMATRIX_POP_WIDTH,
      "-" * POPMATRIX_ANCHOR_WIDTH
    )

    rows.each do |r|
      radius = format("%.0f", r[:radius_km])
      anchor = r[:max_anchor].to_s[0, POPMATRIX_ANCHOR_WIDTH]
      puts format(
        row_fmt,
        radius,
        r[:rows_with_pop].to_s,
        r[:total_pop].to_s,
        r[:p_pop].to_s,
        r[:a_pop].to_s,
        r[:max_pop].to_s,
        anchor
      )
    end
  rescue Mtaani::MtaaniError => e
    abort e.message
  end

end   # namespace
