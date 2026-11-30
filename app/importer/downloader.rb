# frozen_string_literal: true

require "fileutils"
require "net/http"
require "open3"
require "uri"
require_relative "../../lib/mtaani/environ"
require_relative "../../lib/mtaani/error"

# **************************************
module Mtaani
  class Importer
# **************************************
    # Streams GeoNames reference TSVs and dataset ZIP archives into +staging_dir+
    # and extracts dataset text payloads using system +unzip+.
    #
    # Class Parameters:
    # - +datasets+ [Array<String>] canonical dataset codes (e.g., ["US", "TZ"]).
    # - +staging_dir+ [String] destination directory for downloads and extracted TSVs.
    # - +force+ [Boolean] re-download existing non-empty cached files when true.
    # - +base_url+ [String] GeoNames dump directory URL (default: +Environ::GEONAMES_DUMP_BASE_URL+).
# **************************************
    class Downloader
# **************************************

      attr_reader :datasets, :staging_dir, :force, :base_url

# **************************************
      # Initializes a GeoNames dataset downloader for the given staging workspace.
      #
      # @param datasets [Array<String>] normalized dataset codes
      # @param staging_dir [String] workspace directory for archives and TSV files
      # @param force [Boolean] bypass local staging cache when true
      # @param base_url [String] remote GeoNames dump base URL
# **************************************
      def initialize(datasets:, staging_dir:, force: false, base_url: Environ::GEONAMES_DUMP_BASE_URL)
        @datasets    = Array(datasets)
        @staging_dir = staging_dir
        @force       = !!force
        @base_url    = base_url.to_s.sub(%r{/+\z}, "")
      end

# **************************************
      # Downloads all required GeoNames reference files and dataset archives,
      # unpacking dataset ZIP archives into +staging_dir+.
      #
      # @return [Hash] +{ reference: Hash<Symbol, String>, datasets: Hash<String, String> }+
      # @raise [Mtaani::MajorError] if any download or archive extraction fails
# **************************************
      def download_all
        FileUtils.mkdir_p(@staging_dir)

        reference_paths = Environ::GEONAMES_REFERENCE_FILES.each_with_object({}) do |(key, filename), acc|
          dest = File.join(@staging_dir, filename)
          fetch_file("#{@base_url}/#{filename}", dest)
          acc[key] = dest
        end

        dataset_paths = @datasets.each_with_object({}) do |code, acc|
          zip_path = File.join(@staging_dir, "#{code}.zip")
          txt_path = File.join(@staging_dir, "#{code}.txt")

          fetch_file("#{@base_url}/#{code}.zip", zip_path)
          extract_archive(zip_path, txt_path)
          acc[code] = txt_path
        end

        { reference: reference_paths, datasets: dataset_paths }
      end

# **************************************
      # Streams a single remote URL to +dest_path+, honoring staging cache unless +force+.
      #
      # @param url_string [String] source HTTP/HTTPS URL
      # @param dest_path [String] destination file path
      # @return [String] resolved +dest_path+
      # @raise [Mtaani::MajorError] on HTTP failure, redirect limit, or empty output
# **************************************
      def fetch_file(url_string, dest_path)
        if !@force && File.exist?(dest_path) && File.size?(dest_path).to_i > 0
          Environ.log_info("Using cached GeoNames file: #{dest_path}")
          return dest_path
        end

        Environ.log_info("Downloading #{url_string} -> #{dest_path}")
        stream_http_to_file(URI.parse(url_string), dest_path, Environ::MAX_HTTP_REDIRECTS)

        unless File.exist?(dest_path) && File.size?(dest_path).to_i > 0
          raise Mtaani::MajorError, "Downloaded file is empty: #{dest_path}"
        end

        dest_path
      end

# **************************************
      # Extracts +zip_path+ into +staging_dir+ via system +unzip+ and verifies +expected_txt_path+.
      #
      # @param zip_path [String] path to downloaded +.zip+ archive
      # @param expected_txt_path [String] expected extracted +.txt+ file path
      # @return [String] +expected_txt_path+
      # @raise [Mtaani::MajorError] if +unzip+ fails or expected TSV is missing
# **************************************
      def extract_archive(zip_path, expected_txt_path)
        if !@force && File.exist?(expected_txt_path) && File.size?(expected_txt_path).to_i > 0
          Environ.log_info("Using cached extracted TSV: #{expected_txt_path}")
          return expected_txt_path
        end

        Environ.log_info("Extracting #{zip_path} into #{@staging_dir}")
        output, status = Open3.capture2e("unzip", "-o", zip_path, "-d", @staging_dir)
        unless status.success?
          raise Mtaani::MajorError, "Failed to extract #{zip_path}: #{output.strip}"
        end

        unless File.exist?(expected_txt_path) && File.size?(expected_txt_path).to_i > 0
          raise Mtaani::MajorError, "Expected extracted file missing or empty: #{expected_txt_path}"
        end

        expected_txt_path
      end

      private

# **************************************
      # Follows HTTP redirects up to +redirects_remaining+ and streams response chunks to disk.
# **************************************
      def stream_http_to_file(uri, dest_path, redirects_remaining)
        raise Mtaani::MajorError, "Too many HTTP redirects downloading #{uri}" if redirects_remaining <= 0

        tmp_path = "#{dest_path}.part"
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = (uri.scheme == "https")

        request = Net::HTTP::Get.new(uri.request_uri)
        http.request(request) do |response|
          case response
          when Net::HTTPRedirection
            location = response["location"]
            raise Mtaani::MajorError, "Redirect missing Location header for #{uri}" if location.to_s.empty?

            next_uri = URI.join(uri.to_s, location)
            return stream_http_to_file(next_uri, dest_path, redirects_remaining - 1)
          when Net::HTTPSuccess
            File.open(tmp_path, "wb") do |file|
              response.read_body { |chunk| file.write(chunk) }
            end
            FileUtils.mv(tmp_path, dest_path)
          else
            raise Mtaani::MajorError, "HTTP #{response.code} downloading #{uri}: #{response.message}"
          end
        end
      rescue StandardError => e
        FileUtils.rm_f(tmp_path) if tmp_path
        raise e if e.is_a?(Mtaani::MajorError)

        raise Mtaani::MajorError, "Download error for #{uri}: #{e.message}"
      end

# **************************************
    end   # class
  end   # class
end  # module
