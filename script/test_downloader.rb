#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"
require_relative "../config/boot"
require_relative "../app/importer"

def assert(condition, message)
  raise "ASSERTION FAILED: #{message}" unless condition
end

def assert_raises(error_class, message)
  yield
  raise "ASSERTION FAILED (expected #{error_class}): #{message}"
rescue error_class
  true
end

Dir.mktmpdir("mtaani_downloader_test_") do |tmpdir|
  # 1. Build a real ZIP archive fixture for TZ using Python/Ruby or system zip/unzip
  src_txt = File.join(tmpdir, "TZ.txt")
  File.write(src_txt, "160263\tDar es Salaam\tDar es Salaam\t\t-6.82349\t39.26951\tP\tPPLC\tTZ\t\t23\t\t\t\t2698652\t\t24\tAfrica/Dar_es_Salaam\t2023-01-01\n")

  zip_dir = File.join(tmpdir, "staging")
  FileUtils.mkdir_p(zip_dir)
  zip_path = File.join(zip_dir, "TZ.zip")

  # Create valid ZIP archive via Ruby zlib/raw local header or system python3 zipfile
  cmd = ["python3", "-c", "import zipfile, sys; z = zipfile.ZipFile(sys.argv[1], 'w'); z.write(sys.argv[2], 'TZ.txt'); z.close()", zip_path, src_txt]
  out, status = Open3.capture2e(*cmd)
  raise "Failed to build test zip fixture: #{out}" unless status.success?

  # Seed cached reference files in staging_dir
  Mtaani::Environ::GEONAMES_REFERENCE_FILES.each_value do |filename|
    File.write(File.join(zip_dir, filename), "# fixture #{filename}\n")
  end

  # 2. Verify cache hit + archive extraction via Importer#download_datasets
  importer = Mtaani::Importer.new(datasets: ["TZ"], staging_dir: zip_dir, force: false)
  result = importer.download_datasets

  assert(result[:reference].keys.sort == %i[admin1 admin2 countries feature_codes], "Unexpected reference keys")
  result[:reference].each_value do |path|
    assert(File.exist?(path), "Missing reference file #{path}")
  end

  extracted_tz = result[:datasets]["TZ"]
  assert(extracted_tz == File.join(zip_dir, "TZ.txt"), "Expected extracted TZ.txt path")
  assert(File.exist?(extracted_tz) && File.read(extracted_tz).include?("Dar es Salaam"), "Extracted TZ.txt content mismatch")
  puts "PASS [Downloader]: cached reference files and ZIP archive extraction verified"

  # 3. Verify corrupted ZIP raises Mtaani::MajorError
  bad_zip = File.join(zip_dir, "BAD.zip")
  File.write(bad_zip, "not a zip file")
  downloader = Mtaani::Importer::Downloader.new(datasets: ["TZ"], staging_dir: zip_dir, force: true)
  assert_raises(Mtaani::MajorError, "Expected MajorError on corrupt ZIP archive") do
    downloader.extract_archive(bad_zip, File.join(zip_dir, "BAD.txt"))
  end
  puts "PASS [Downloader#extract_archive]: rejected corrupt ZIP archive with MajorError"

  # 4. Verify HTTP error handling raises Mtaani::MajorError
  assert_raises(Mtaani::MajorError, "Expected MajorError on unreachable/invalid HTTP host") do
    downloader.fetch_file("http://127.0.0.1:1/nonexistent.txt", File.join(zip_dir, "fail.txt"))
  end
  puts "PASS [Downloader#fetch_file]: wrapped network/HTTP failures in MajorError"
end
