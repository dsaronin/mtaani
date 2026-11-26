# frozen_string_literal: true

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
