# frozen_string_literal: true

require "fileutils"
require "securerandom"

VERSION_FILE = "lib/mtaani/version.rb"

# ------------------------------------------------------
desc "Displays the current version"
# ------------------------------------------------------
task :version do
  current_version = File.read(VERSION_FILE).match(/VERSION = "(\d+\.\d+)"/)[1]
  puts "Current MTAANI Version: #{current_version}"
end

# ------------------------------------------------------
desc "Increments the major version number and resets minor to 0"
# ------------------------------------------------------
task :bump_major do
  current_version = File.read(VERSION_FILE).match(/VERSION = "(\d+\.\d+)"/)[1]
  major, _minor = current_version.split(".").map(&:to_i)
  new_version = "#{major + 1}.0"

  content = File.read(VERSION_FILE)
  new_content = content.gsub(/VERSION = "\d+\.\d+"/, "VERSION = \"#{new_version}\"")
  File.write(VERSION_FILE, new_content)

  puts "Version bumped from #{current_version} to #{new_version}"
end

# ------------------------------------------------------
desc "Increments the minor version number"
# ------------------------------------------------------
task :bump_minor do
  current_version = File.read(VERSION_FILE).match(/VERSION = "(\d+\.\d+)"/)[1]
  major, minor = current_version.split(".").map(&:to_i)
  new_version = "#{major}.#{minor + 1}"

  content = File.read(VERSION_FILE)
  new_content = content.gsub(/VERSION = "\d+\.\d+"/, "VERSION = \"#{new_version}\"")
  File.write(VERSION_FILE, new_content)

  puts "Version bumped from #{current_version} to #{new_version}"
end

# ------------------------------------------------------
desc "Commits to repository with version and custom message"
# ------------------------------------------------------
task :release, [:msg] do |_t, args|
  version = File.read(VERSION_FILE).match(/VERSION = "(\d+\.\d+)"/)[1]
  commit_message = "v#{version}"
  commit_message += " - #{args[:msg]}" if args[:msg] && !args[:msg].empty?

  system("git add .")
  system("git commit -m '#{commit_message}'")
  puts "Git commit for version #{version}"
end

# ------------------------------------------------------
desc "Generate secret string"
# ------------------------------------------------------
task :gensecret do
  puts "Generated Secret String: #{SecureRandom.hex(64)}"
end

# ------------------------------------------------------
desc "Checks for system package dependencies using pkgcheck.sh"
# ------------------------------------------------------
task :packages do
  unless system("./pkgcheck.sh")
    abort "Dependency check failed."
  end
end

namespace :db do

# ------------------------------------------------------
  desc "Ingest GeoNames datasets into SQLite (e.g., rake 'db:ingest[US,TZ]')"
# ------------------------------------------------------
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

# ------------------------------------------------------
  desc "Verify SQLite GeoNames database schema, spatial parity, and anchors (e.g., rake db:verify)"
# ------------------------------------------------------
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

MS_PER_SECOND     = 1_000.0
  PROBE_ADMIN_WIDTH = 10
  PROBE_NAME_WIDTH  = PROBE_ADMIN_WIDTH * 2
  PROBE_CODE_WIDTH  = 7
  PROBE_DIST_WIDTH  = 6
  PROBE_ELEV_WIDTH  = 6
  PROBE_POP_WIDTH   = 10
  PROBE_POP_CLASSES = %w[P A].freeze

  print_wall_clock = lambda do |start_clock|
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_clock
    puts format("\nWall clock: %.3fs (%.1f ms)", elapsed, elapsed * MS_PER_SECOND)
  end

# ------------------------------------------------------
  desc "Probe P. and A. records within radius_km (default 5) of lat,lon (e.g., rake 'db:probe_pop[37.8086,-122.2564,5]')"
# ------------------------------------------------------
  task :probe_pop, [:lat, :lon, :radius_km] do |_t, args|
    start_clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    require_relative "config/boot"
    require_relative "app/geo_probe"

    target = Mtaani::GeoTag.new_from_raw(args[:lat], args[:lon])
    rows   = Mtaani::GeoProbe.new.probe(
      target,
      radius_km: args[:radius_km]
    ).select { |r| PROBE_POP_CLASSES.include?(r[:code].to_s.split(".").first) }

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
      dist   = format("%.1f", r[:dist_km])
      elev   = r[:elev_m].nil? ? "-" : r[:elev_m].to_s
      pop    = r[:pop].to_i.to_s
      code   = r[:code].to_s[0, PROBE_CODE_WIDTH]
      admin3 = (r[:admin3] || "-").to_s[0, PROBE_ADMIN_WIDTH]
      admin2 = (r[:admin2] || "-").to_s[0, PROBE_ADMIN_WIDTH]
      admin1 = (r[:admin1] || "-").to_s[0, PROBE_ADMIN_WIDTH]

      puts format(row_fmt, flag, name, dist, elev, pop, code, admin3, admin2, admin1, r[:country_code])
    end

    print_wall_clock.call(start_clock)
  rescue Mtaani::MtaaniError => e
    abort e.message
  end

  PROBE_FEAT_NAME_WIDTH = 40
  PROBE_FEAT_WT_WIDTH   = 6

# ------------------------------------------------------
  desc "Probe non-P./A. feature records within radius_km (default 5) sorted nearest-to-farthest (e.g., rake 'db:probe_feature[38.7630,-120.3272,5]')"
# ------------------------------------------------------
  task :probe_feature, [:lat, :lon, :radius_km] do |_t, args|
    start_clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    require_relative "config/boot"
    require_relative "app/geo_probe"

    target = Mtaani::GeoTag.new_from_raw(args[:lat], args[:lon])
    rows   = Mtaani::GeoProbe.new.probe_features(
      target,
      radius_km: args[:radius_km]
    )

    row_fmt = "| %-#{PROBE_FEAT_NAME_WIDTH}s | %#{PROBE_DIST_WIDTH}s | %-#{PROBE_CODE_WIDTH}s | %#{PROBE_FEAT_WT_WIDTH}s |"

    puts format(row_fmt, "name", "(km)", "code", "weight")
    puts format(
      "|-%-#{PROBE_FEAT_NAME_WIDTH}s-|-%#{PROBE_DIST_WIDTH}s-|-%-#{PROBE_CODE_WIDTH}s-|-%#{PROBE_FEAT_WT_WIDTH}s-|",
      "-" * PROBE_FEAT_NAME_WIDTH, "-" * PROBE_DIST_WIDTH,
      "-" * PROBE_CODE_WIDTH, "-" * PROBE_FEAT_WT_WIDTH
    )

    rows.each do |r|
      puts format(
        row_fmt,
        r[:name].to_s[0, PROBE_FEAT_NAME_WIDTH],
        format("%.1f", r[:dist_km]),
        r[:code].to_s[0, PROBE_CODE_WIDTH],
        r[:subtype_weight].to_s
      )
    end

    print_wall_clock.call(start_clock)
  rescue Mtaani::MtaaniError => e
    abort e.message
  end

RADAR_LENS_COL_WIDTHS  = [4, 18, 22, 18, 4, 22, 9, 6, 4, 3].freeze
  RADAR_LENS_HEADERS     = [
    "Lens",
    "Pop-k [5, 10, 20]",
    "Dens [5, 10, 20] /km2",
    "Z-Cap% [5, 10, 20]",
    "S@5",
    "Anchor Name",
    "AnchorPop",
    "Dist",
    "Brg",
    "Wt"
  ].freeze
  RADAR_LENS_ALIGNMENTS  = %i[left left left left right left right right right right].freeze
  RADAR_INNER_TIER_COUNT = 3
  RADAR_PERCENT_SCALE    = 100.0
  RADAR_KILO_SCALE       = 1_000.0
  RADAR_EMPTY_CELL       = "-"

  RADAR_CALIBRATIONS_1 = [
    { label: "369 Palm Oakland CA",    lat: 37.8104,  lon: -122.2564 },
    { label: "Mikocheni B, Dar TZ", lat: -6.7686,  lon: 39.2536 },
    { label: "San Leandro, CA",          lat: 37.7249,  lon: -122.1561 },
    { label: "Mount Wilson, CA",    lat: 34.2243,  lon: -118.0570 },
    { label: "Irente Viewpoint, TZ",     lat: -4.7917,  lon: 38.2817 },
    { label: "Mombo, TZ",          lat: -4.8833,  lon: 38.2833 },
    { label: "Twin Lakes, CA",           lat: 38.1519,  lon: -119.3447 },
    { label: "Sand Flat CG, CA", lat: 38.7630,  lon: -120.3272 }
  ].freeze

  RADAR_CALIBRATIONS_2 = [
    { label: "HonoluluHI", lat: 21.2922,  lon: -157.8500  },
    { label: "Kawela  HI", lat: 21.7064,  lon: -157.9803  },
    { label: "TuTu Rg VI", lat: 18.3350,  lon:  -64.8731  },
    { label: "Masaki Dar", lat: -6.7419,  lon:   39.28495 },
    { label: "Napuru  TZ", lat: -3.3223,  lon:   36.7215  },
    { label: "Arusha TZ ", lat: -3.3699,  lon:   36.6813  },
    { label: "ZanzibarTZ", lat: -6.1690,  lon:   39.1997  },
    { label: "Misaki  TZ", lat: -5.1704,  lon:   34.0283  }
  ].freeze

RADAR_CALIBRATIONS_3 = [
    { label: "bülbül    ", lat: 41.0405,  lon:   28.9796  },
    { label: "A", lat: -6.7686,  lon: 39.2536 },
    { label: "A", lat: 37.7249,  lon: -122.1561 },
    { label: "A", lat: 34.2243,  lon: -118.0570 },
    { label: "A", lat: -4.7917,  lon: 38.2817 },
    { label: "A", lat: -4.8833,  lon: 38.2833 },
    { label: "A", lat: 38.1519,  lon: -119.3447 },
    { label: "A", lat: 38.7630,  lon: -120.3272 }
  ].freeze


# ------------------------------------------------------
  desc "Render empirical 7-lens GeopopRadar tables (e.g., rake 'db:geopop_radar[34.2243,-118.0570]')"
# ------------------------------------------------------
  task :geopop_radar, [:lat, :lon] do |_t, args|
    require_relative "config/boot"
    require_relative "app/geopop_radar"

    format_k_pop = lambda do |pop|
      pop.zero? ? RADAR_EMPTY_CELL : (pop / RADAR_KILO_SCALE).round.to_s
    end

    targets = if args[:lat].to_s.strip.empty? && args[:lon].to_s.strip.empty?
                RADAR_CALIBRATIONS_2.map do |bm|
                  { label: bm[:label], geotag: Mtaani::GeoTag.new_from_raw(bm[:lat], bm[:lon]) }
                end
              else
                tag = Mtaani::GeoTag.new_from_raw(args[:lat], args[:lon])
                [{ label: "Custom #{tag}", geotag: tag }]
              end

    row_fmt = RADAR_LENS_COL_WIDTHS.zip(RADAR_LENS_ALIGNMENTS).map do |width, align|
      align == :left ? "%-#{width}s" : "%#{width}s"
    end.join(" | ").then { |inner| "| #{inner} |" }

    sep_line = RADAR_LENS_COL_WIDTHS.map { |width| "-" * width }.join("-|-").then { |inner| "|-#{inner}-|" }
    probe    = Mtaani::GeoProbe.new

    targets.each do |entry|
      radar = Mtaani::GeopopRadar.new(entry[:geotag], probe: probe)
      puts
      puts format(
        "=== %s (%s) | Z@60 Pop: %sk (%.0f /km2) ===",
        entry[:label],
        radar.target_geotag,
        format_k_pop.call(radar.envelope_pop),
        radar.envelope_density
      )
      puts format(row_fmt, *RADAR_LENS_HEADERS)
      puts sep_line

format_arrow_fields = lambda do |arrow|
        [
          arrow ? arrow.name.to_s[0, RADAR_LENS_COL_WIDTHS[5]] : RADAR_EMPTY_CELL,
          arrow ? format_k_pop.call(arrow.population) : RADAR_EMPTY_CELL,
          arrow ? format("%.1f", arrow.distance_km) : RADAR_EMPTY_CELL,
          arrow ? format("%.0f", arrow.bearing_deg) : RADAR_EMPTY_CELL,
          arrow ? arrow.weight.to_s : "0"
        ]
      end

      lenses = [radar.center_lens, *radar.hex_lenses]
      lenses.each do |lens|
        lens_label = lens.id == :center ? "X" : "J#{lens.id.to_s.delete_prefix('hex_')}"
        pops_str   = "[#{lens.pops.first(RADAR_INNER_TIER_COUNT).map { |p| format_k_pop.call(p) }.join(', ')}]"
        dens_str   = "[#{lens.densities.first(RADAR_INNER_TIER_COUNT).map { |d| format('%.0f', d) }.join(', ')}]"
        zcap_str   = "[#{lens.z_capture_ratios.first(RADAR_INNER_TIER_COUNT).map { |r| format('%.0f', r * RADAR_PERCENT_SCALE) }.join(', ')}]"
        spot_str   = lens.spot_count_5km ? lens.spot_count_5km.to_s : RADAR_EMPTY_CELL

        puts format(
          row_fmt,
          lens_label, pops_str, dens_str, zcap_str, spot_str,
          *format_arrow_fields.call(lens.arrow)
        )

        next unless lens.id == :center

        puts format(
          row_fmt,
          "X@5",
          "[#{format_k_pop.call(lens.pops.first)}]",
          "[#{format('%.0f', lens.densities.first)}]",
          "[#{format('%.0f', lens.z_capture_ratios.first * RADAR_PERCENT_SCALE)}]",
          spot_str,
          *format_arrow_fields.call(lens.local_arrow)
        )
      end
    end
rescue Mtaani::MtaaniError => e
    abort e.message
  end

  CLASSIFY_CALIBRATIONS = [
    *RADAR_CALIBRATIONS_1,
    *RADAR_CALIBRATIONS_2,
    { label: "Avalon Catalina, CA",  lat: 33.3428,  lon: -118.3282 },
    { label: "Lone Pine, CA",        lat: 36.6060,  lon: -118.0629 },
    { label: "Donner Pass, CA",      lat: 39.3177,  lon: -120.3266 },
    { label: "Altamont Pass, CA",    lat: 37.7438,  lon: -121.6533 },
    { label: "Pollock Pines, CA",    lat: 38.7613,  lon: -120.5866 },
    { label: "Orinda, CA",           lat: 37.8771,  lon: -122.1797 },
    { label: "Eureka, CA",           lat: 40.8021,  lon: -124.1637 },
    { label: "Springfield, OR",      lat: 44.0462,  lon: -123.0220 },
    { label: "Lushoto, TZ",          lat: -4.7833,  lon:   38.2833 },
    { label: "Mbezi Beach, Dar TZ",  lat: -6.7064,  lon:   39.2225 },
    { label: "Downtown LA, CA",      lat: 34.0522,  lon: -118.2437 },
    { label: "Shinjuku, Tokyo JP",   lat: 35.6938,  lon:  139.7034 }
  ].freeze

  CLASSIFY_COL_WIDTHS = [20, 22, 5, 6, 28, 28, 9, 11].freeze
  CLASSIFY_HEADERS    = [
    "Site",
    "(Pop, Geom) Tuple",
    "Urban",
    "Radius",
    "Gravity Arrow",
    "Local Arrow",
    "Arrow Pop",
    "Arrow Class"
  ].freeze
  CLASSIFY_ALIGNMENTS = %i[left left left right left left right left].freeze

  DEBUG_CLASSIFY_COL_WIDTHS = [20, 22, 5, 6, 36, 28, 28, 11, 36].freeze
  DEBUG_CLASSIFY_HEADERS    = [
    "Site",
    "(Pop, Geom) Tuple",
    "Urban",
    "Radius",
    "(Z, J, X) Tokens",
    "Gravity Arrow",
    "Local Arrow",
    "Arrow Class",
    "FSM Path"
  ].freeze
  DEBUG_CLASSIFY_ALIGNMENTS = %i[left left left right left left left left left].freeze
  CLASSIFY_PATH_SEP         = " -> "

  resolve_classify_targets = lambda do |args|
    if args[:lat].to_s.strip.empty? && args[:lon].to_s.strip.empty?
      CLASSIFY_CALIBRATIONS.map do |bm|
        { label: bm[:label].strip, geotag: Mtaani::GeoTag.new_from_raw(bm[:lat], bm[:lon]) }
      end
    else
      tag = Mtaani::GeoTag.new_from_raw(args[:lat], args[:lon])
      [{ label: tag.to_s, geotag: tag }]
    end
  end

  format_table_frame = lambda do |widths, alignments|
    row_fmt = widths.zip(alignments).map do |width, align|
      align == :left ? "%-#{width}s" : "%#{width}s"
    end.join(" | ").then { |inner| "| #{inner} |" }

    sep_line = widths.map { |width| "-" * width }.join("-|-").then { |inner| "|-#{inner}-|" }
    [row_fmt, sep_line]
  end

  format_arrow_summary = lambda do |arrow|
    next RADAR_EMPTY_CELL unless arrow

    "#{arrow.name} (#{format('%.1f', arrow.distance_km)}km #{format('%.0f', arrow.bearing_deg)}d)"
  end

# ------------------------------------------------------
  desc "Classify location tuple and enriched GravityArrow (e.g., rake 'db:classify[37.8104,-122.2564]')"
# ------------------------------------------------------
  task :classify, [:lat, :lon] do |_t, args|
    start_clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    require_relative "config/boot"
    require_relative "app/classify"

    targets           = resolve_classify_targets.call(args)
    row_fmt, sep_line = format_table_frame.call(CLASSIFY_COL_WIDTHS, CLASSIFY_ALIGNMENTS)
    probe             = Mtaani::GeoProbe.new

    puts format(row_fmt, *CLASSIFY_HEADERS)
    puts sep_line

    targets.each do |entry|
      sol     = Mtaani::Classify.geo_classify(entry[:geotag], probe: probe)
      tuple_s = "(#{sol.population_class}, #{sol.geometry_class})"
      arrow   = sol.gravity_arrow
      arr_s   = format_arrow_summary.call(arrow)
      larr_s  = format_arrow_summary.call(sol.local_gravity_arrow)
      apop_s  = arrow ? "#{(arrow.population / RADAR_KILO_SCALE).round}k" : RADAR_EMPTY_CELL
      acls_s  = arrow&.population_class ? arrow.population_class.to_s : RADAR_EMPTY_CELL

      puts format(
        row_fmt,
        entry[:label].to_s[0, CLASSIFY_COL_WIDTHS[0]],
        tuple_s[0, CLASSIFY_COL_WIDTHS[1]],
        sol.is_urban.to_s,
        "#{sol.feature_capture_radius} km",
        arr_s[0, CLASSIFY_COL_WIDTHS[4]],
        larr_s[0, CLASSIFY_COL_WIDTHS[5]],
        apop_s[0, CLASSIFY_COL_WIDTHS[6]],
        acls_s[0, CLASSIFY_COL_WIDTHS[7]]
      )
    end

    print_wall_clock.call(start_clock)
  rescue Mtaani::MtaaniError => e
    abort e.message
  end

# ------------------------------------------------------
  desc "Classify location tuple with (Z, J, X) tokens and FSM trace (e.g., rake 'db:debug_classify[37.8104,-122.2564]')"
# ------------------------------------------------------
  task :debug_classify, [:lat, :lon] do |_t, args|
    require_relative "config/boot"
    require_relative "app/classify"

    targets           = resolve_classify_targets.call(args)
    row_fmt, sep_line = format_table_frame.call(DEBUG_CLASSIFY_COL_WIDTHS, DEBUG_CLASSIFY_ALIGNMENTS)
    probe             = Mtaani::GeoProbe.new

    puts format(row_fmt, *DEBUG_CLASSIFY_HEADERS)
    puts sep_line

    targets.each do |entry|
      sol     = Mtaani::Classify.geo_classify(entry[:geotag], probe: probe)
      tuple_s = "(#{sol.population_class}, #{sol.geometry_class})"
      tokens  = sol.radar_lex_tokens
      tok_s   = "(#{tokens.z_tier}, #{tokens.j_horizon}, #{tokens.x_profile})"
      arrow   = sol.gravity_arrow
      arr_s   = format_arrow_summary.call(arrow)
      larr_s  = format_arrow_summary.call(sol.local_gravity_arrow)
      acls_s  = arrow&.population_class ? arrow.population_class.to_s : RADAR_EMPTY_CELL
      path_s  = sol.transition_path.join(CLASSIFY_PATH_SEP)

      puts format(
        row_fmt,
        entry[:label].to_s[0, DEBUG_CLASSIFY_COL_WIDTHS[0]],
        tuple_s[0, DEBUG_CLASSIFY_COL_WIDTHS[1]],
        sol.is_urban.to_s,
        "#{sol.feature_capture_radius} km",
        tok_s[0, DEBUG_CLASSIFY_COL_WIDTHS[4]],
        arr_s[0, DEBUG_CLASSIFY_COL_WIDTHS[5]],
        larr_s[0, DEBUG_CLASSIFY_COL_WIDTHS[6]],
        acls_s[0, DEBUG_CLASSIFY_COL_WIDTHS[7]],
        path_s[0, DEBUG_CLASSIFY_COL_WIDTHS[8]]
      )
    end
  rescue Mtaani::MtaaniError => e
    abort e.message
  end
# ------------------------------------------------------

LOCATE_COL_WIDTHS = [20, 18, 18, 16, 7, 56].freeze
  LOCATE_HEADERS    = %w[Site Local County Province Country Features].freeze
  LOCATE_ALIGNMENTS = %i[left left left left left left].freeze

  format_geo_places = lambda do |places, mode: :name|
    next RADAR_EMPTY_CELL if places.nil? || places.empty?

    places.map do |gp|
      case mode
      when :code
        gp.code.to_s.empty? ? gp.name : gp.code
      when :feature
        meta = []
        meta << gp.code unless gp.code.to_s.empty?
        meta << gp.distance.ceil.to_s unless gp.distance.nil?
        meta.empty? ? gp.name : "#{gp.name} [#{meta.join(' ')}]"
      else
        gp.name
      end
    end.join("; ")
  end

# ------------------------------------------------------
  desc "Resolve full LocationDataset hierarchy across benchmarks or coordinates (e.g., rake 'db:locate[37.8104,-122.2564]')"
# ------------------------------------------------------
  task :locate, [:lat, :lon, :max_features] do |_t, args|
    start_clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    require_relative "config/boot"
    require_relative "app/location_dataset"

    targets           = resolve_classify_targets.call(args)
    row_fmt, sep_line = format_table_frame.call(LOCATE_COL_WIDTHS, LOCATE_ALIGNMENTS)
    dataset           = Mtaani::LocationDataset.new

    puts format(row_fmt, *LOCATE_HEADERS)
    puts sep_line

    targets.each do |entry|
      params = { lat: entry[:geotag].lat, lon: entry[:geotag].lon }
      params[:max_features] = args[:max_features].to_i unless args[:max_features].to_s.strip.empty?

      query = Mtaani::LocationData.new_from_params(params)
      geo   = dataset.locate_in_dataset(query).geo_data

      local_s    = format_geo_places.call(geo.local, mode: :name)
      county_s   = format_geo_places.call(geo.admins, mode: :name)
      province_s = format_geo_places.call(geo.region, mode: :name)
      country_s  = format_geo_places.call(geo.nation, mode: :code)
      features_s = format_geo_places.call(geo.features, mode: :feature)

      puts format(
        row_fmt,
        entry[:label].to_s[0, LOCATE_COL_WIDTHS[0]],
        local_s[0, LOCATE_COL_WIDTHS[1]],
        county_s[0, LOCATE_COL_WIDTHS[2]],
        province_s[0, LOCATE_COL_WIDTHS[3]],
        country_s[0, LOCATE_COL_WIDTHS[4]],
        features_s[0, LOCATE_COL_WIDTHS[5]]
      )
    end

    print_wall_clock.call(start_clock)
  rescue Mtaani::MtaaniError => e
    abort e.message
  end
# ------------------------------------------------------
end   # namespace
# ------------------------------------------------------
