require 'open-uri'
require 'timeout'
require 'ssrf_filter'
require 'addressable/uri'
require 'carrierwave/downloader/remote_file'

module CarrierWave
  module Downloader
    class Base
      include CarrierWave::Utilities::Uri

      # Leftovers from pasting, removed before parsing as in the first steps of
      # https://url.spec.whatwg.org/#concept-basic-url-parser
      LEADING_TRAILING_JUNK = /\A[\x00-\x20]+|[\x00-\x20]+\z/.freeze
      EMBEDDED_JUNK = /[\t\n\r]/.freeze
      # Matches a host name with an optional port, but not a scheme like 'http://' or 'data:'
      HOSTISH = /\A[[:alnum:]][[:alnum:]\-._]*(?::\d+)?(?:[\/?#]|\z)/.freeze
      DEFAULT_SCHEME = 'https'.freeze
      # The most a download may read when the uploader's size_range sets no maximum
      DEFAULT_MAX_SIZE = 50 * 1024 * 1024
      # By default, a download is given this many seconds, plus as many as it needs to read
      # the most it may read at the slowest rate below
      TIME_ALLOWANCE = 10
      SLOWEST_RATE = 1024 * 1024 # bytes per second

      # Raised in the thread downloading when its time is up. Not a Timeout::Error, which
      # Net::HTTP takes for a failed attempt and retries
      class TimeLimitExceeded < StandardError; end
      private_constant :TimeLimitExceeded

      attr_reader :uploader

      def initialize(uploader)
        @uploader = uploader
      end

      ##
      # Downloads a file from given URL and returns a RemoteFile.
      #
      # === Parameters
      #
      # [url (String)] The URL where the remote file is stored
      # [remote_headers (Hash)] Request headers
      #
      def download(url, remote_headers = {})
        @current_download_retry_count = 0
        headers = remote_headers.
          reverse_merge('User-Agent' => "CarrierWave/#{CarrierWave::VERSION}")
        uri = process_uri(url.to_s)
        max_size = max_download_size
        seconds = time_limit(max_size)
        begin
          # Covers the whole exchange, as the headers, interim responses and redirects can
          # be dragged out as much as the body
          response = Timeout.timeout(seconds, TimeLimitExceeded) { fetch(uri, headers, max_size) }
        rescue TimeLimitExceeded
          # Another attempt would run over as well
          raise CarrierWave::DownloadError, "could not download file: it took longer than #{seconds.round} seconds"
        rescue CarrierWave::IntegrityError, CarrierWave::DownloadError
          # Going over what the download may read would happen again
          raise
        rescue StandardError => e
          if @current_download_retry_count < @uploader.download_retry_count
            @current_download_retry_count += 1
            sleep @uploader.download_retry_wait_time
            retry
          else
            raise CarrierWave::DownloadError, "could not download file: #{e.message}"
          end
        end
        CarrierWave::Downloader::RemoteFile.new(response)
      end

      ##
      # Processes the given URL by parsing it, and escaping if necessary. Public to allow overriding.
      #
      # Never decodes, as that would make %2F and '/', %2B and '+' indistinguishable.
      #
      # === Parameters
      #
      # [url (String)] The URL where the remote file is stored
      #
      def process_uri(source)
        uri = Addressable::URI.parse(normalize_input(source))
        uri.host = uri.normalized_host
        uri.path = sanitize_component(uri.path, SANITIZE_PATH) if uri.path
        uri.query = sanitize_component(uri.query, SANITIZE_QUERY) if uri.query
        uri.fragment = sanitize_component(uri.fragment, SANITIZE_FRAGMENT) if uri.fragment
        URI.parse(uri.to_s)
      rescue URI::InvalidURIError, Addressable::URI::InvalidURIError
        raise CarrierWave::DownloadError, "couldn't parse URL: #{source}"
      end

      ##
      # Cleans up a URL as pasted by an end user, since `remote_#{column}_url=` is meant to be
      # fed from a text field. Public to allow overriding.
      #
      # === Parameters
      #
      # [source (String)] The URL given by the user
      #
      def normalize_input(source)
        source = source.to_s.gsub(LEADING_TRAILING_JUNK, '').gsub(EMBEDDED_JUNK, '')

        return "#{DEFAULT_SCHEME}:#{source}" if source.start_with?('//')
        # Don't promote a local path like '/etc/passwd' into a URL
        return source if source.start_with?('/')
        return "#{DEFAULT_SCHEME}://#{source}" if source.match?(HOSTISH)

        source
      end

      ##
      # If this returns true, SSRF protection will be bypassed.
      # You can override this if you want to allow accessing specific local URIs that are not SSRF exploitable.
      #
      # === Parameters
      #
      # [uri (URI)] The URI where the remote file is stored
      #
      # === Examples
      #
      #     class CarrierWave::Downloader::CustomDownloader < CarrierWave::Downloader::Base
      #       def skip_ssrf_protection?(uri)
      #         uri.hostname == 'localhost' && uri.port == 80
      #       end
      #     end
      #
      #     my_uploader.downloader = CarrierWave::Downloader::CustomDownloader
      #
      def skip_ssrf_protection?(uri)
        @uploader.skip_ssrf_protection
      end

      ##
      # How many seconds a download may take. You can override this to give more or less time.
      #
      # === Parameters
      #
      # [max_size (Integer)] The most the download may read, in bytes
      #
      # === Examples
      #
      #     class CarrierWave::Downloader::CustomDownloader < CarrierWave::Downloader::Base
      #       def time_limit(max_size)
      #         300
      #       end
      #     end
      #
      #     my_uploader.downloader = CarrierWave::Downloader::CustomDownloader
      #
      def time_limit(max_size)
        TIME_ALLOWANCE + max_size.fdiv(SLOWEST_RATE)
      end

    private

      # A file larger than size_range allows would be refused once cached, so reading
      # more than that is never needed
      def max_download_size
        size_range = @uploader.size_range
        size_range.is_a?(::Range) && size_range.end ? size_range.max : DEFAULT_MAX_SIZE
      end

      def fetch(uri, headers, max_size)
        if skip_ssrf_protection?(uri)
          options = {
            content_length_proc: ->(length) { check_download_size!(length, max_size) if length },
            progress_proc: ->(size) { check_download_size!(size, max_size) }
          }
          OpenURI.open_uri(uri, headers.merge(options))
        else
          request = nil
          response = SsrfFilter.get(uri, headers: headers, request_proc: ->(req) { request = req }, **(@uploader.ssrf_filter_options || {})) do |res|
            read_body(res, max_size)
          end
          response.uri = request.uri
          response.value
          response
        end
      end

      def read_body(response, max_size)
        check_download_size!(response.content_length, max_size) if response.content_length
        body = +''
        has_body = response.read_body do |chunk|
          body << chunk
          check_download_size!(body.bytesize, max_size)
        end
        # A response without a body, such as one to HEAD or with 204, keeps its nil
        response.body = body if has_body
      end

      def check_download_size!(size, max_size)
        return if size <= max_size

        raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.max_size_error", max_size: ActiveSupport::NumberHelper.number_to_human_size(max_size))
      end
    end
  end
end
