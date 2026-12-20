require 'securerandom'

module CarrierWave

  class FormNotMultipart < UploadError
    def message
      "You tried to assign a String or a Pathname to an uploader, for security reasons, this is not allowed.\n\n If this is a file upload, please check that your upload form is multipart encoded."
    end
  end

  class CacheCounter
    @@counter = 0

    def self.increment
      @@counter += 1
    end
  end

  ##
  # Generates a unique cache id for use in the caching system
  #
  # === Returns
  #
  # [String] a cache id in the format TIMEINT-PID-COUNTER-RND
  #
  def self.generate_cache_id
    [
      Time.now.utc.to_i,
      SecureRandom.random_number(1_000_000_000_000_000),
      '%04d' % (CarrierWave::CacheCounter.increment % 10_000),
      '%04d' % SecureRandom.random_number(10_000)
    ].map(&:to_s).join('-')
  end

  module Uploader
    module Cache
      extend ActiveSupport::Concern

      include CarrierWave::Uploader::Callbacks
      include CarrierWave::Uploader::Configuration

      included do
        prepend Module.new {
          def initialize(*)
            super
            @staged = false
          end
        }
        attr_accessor :staged
      end

      module ClassMethods

        ##
        # Removes cached files which are older than one day. You could call this method
        # from a rake task to clean out old cached files.
        #
        # You can call this method directly on the module like this:
        #
        #   CarrierWave.clean_cached_files!
        #
        # === Note
        #
        # This only works as long as you haven't done anything funky with your cache_dir.
        # It's recommended that you keep cache files in one place only.
        #
        def clean_cached_files!(seconds=60*60*24)
          (cache_storage || storage).new(new).clean_cache!(seconds)
        end
      end

      ##
      # Returns true if the uploader has been cached
      #
      # === Returns
      #
      # [Bool] whether the current file is cached
      #
      def cached?
        !!@cache_id
      end

      ##
      # Caches the stored file, so that it can be processed. Most processing solutions
      # require the file to be on the local filesystem. It is staged as any assigned
      # file is, so the next save stores the result; use #read for a copy only to read.
      #
      def cache_stored_file!
        cache!
      end

      def sanitized_file
        file
      end
      CarrierWave.deprecator.deprecate_methods(self, sanitized_file: :file)

      ##
      # Returns a String which uniquely identifies the currently cached file for later retrieval
      #
      # === Returns
      #
      # [String] a cache name, in the format TIMEINT-PID-COUNTER-RND/filename.txt
      #
      def cache_name
        File.join(*[cache_id, original_filename].compact) if cache_id
      end

      ##
      # Tells when the given cache id was created, and by returning nil, that it is
      # not one. Override to take cache ids which were made elsewhere.
      #
      # === Parameters
      #
      # [cache_id (String)] the cache id to look at
      #
      # === Returns
      #
      # [Time] when it was created
      #   or
      # [NilClass] if it isn't a cache id
      #
      def parse_cache_id(cache_id)
        # Earlier version used 3 part cache_id. Thus we should allow for
        # the cache_id to have both 3 part and 4 part formats.
        return unless cache_id.to_s =~ /\A(-?\d+)-\d+(-\d{4})?-\d{4}\z/

        Time.at($1.to_i)
      end

      ##
      # Caches the given file. Calls process! to trigger any process callbacks.
      #
      # By default, cache!() uses copy_to(), which operates by copying the file
      # to the cache, then deleting the original file.  If move_to_cache() is
      # overridden to return true, then cache!() uses move_to(), which simply
      # moves the file to the cache.  Useful for large files.
      #
      # === Parameters
      #
      # [new_file (File, IOString, Tempfile)] any kind of file object
      #
      # === Raises
      #
      # [CarrierWave::FormNotMultipart] if the assigned parameter is a string
      #
      def cache!(new_file = file)
        new_file = CarrierWave::SanitizedFile.new(new_file)
        return if new_file.empty?

        raise CarrierWave::FormNotMultipart if new_file.is_path? && ensure_multipart_form

        self.cache_id = CarrierWave.generate_cache_id unless cache_id

        @identifier = nil
        @filename = new_file.filename
        self.original_filename = new_file.filename

        begin
          # first, create a workfile on which we perform processings
          workfile =
            if move_to_cache
              new_file.move_to(File.expand_path(workfile_path, root), permissions, directory_permissions)
            else
              new_file.copy_to(File.expand_path(workfile_path, root), permissions, directory_permissions)
            end

          stage(workfile)

          with_callbacks(:cache, @file) do
            @file = cache_storage.cache!(@file)
          end
        rescue Errno::ENAMETOOLONG
          # How long a name may be is the filesystem's to say, so let it say it
          raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.filename_too_long_error")
        ensure
          FileUtils.rm_rf(workfile_path(''))
        end
      end

      ##
      # Makes sure the cached file is written to the cache storage, which may have
      # deferred it. Needed when the file has to outlive the current request.
      #
      def materialize_cache!
        with_callbacks(:materialize_cache) do
          @file = cache_storage.materialize_cache!(@file) if @file
        end
      end

      ##
      # Retrieves the file with the given cache_name from the cache.
      #
      # === Parameters
      #
      # [cache_name (String)] uniquely identifies a cache file
      #
      # === Raises
      #
      # [CarrierWave::InvalidParameter] if the cache_name is incorrectly formatted.
      #
      def retrieve_from_cache!(cache_name)
        with_callbacks(:retrieve_from_cache, cache_name) do
          self.cache_id, self.original_filename = cache_name.to_s.split('/', 2)
          @filename = original_filename
          stage(cache_storage.retrieve_from_cache!(full_original_filename))
        end
      end

      ##
      # Calculates the path where the cache file should be stored.
      #
      # === Parameters
      #
      # [for_file (String)] name of the file <optional>
      #
      # === Returns
      #
      # [String] the cache path
      #
      def cache_path(for_file=full_original_filename)
        File.join(*[cache_dir, @cache_id, for_file].compact)
      end

    protected

      attr_reader :cache_id

    private

      ##
      # Takes the given file on as this uploader's own, be it one being uploaded or one
      # already in the cache, whose name the application was handed back. What a file
      # holds is whatever put it there, so this is where it is checked. A cache entry
      # which is not there is taken as no file, even should one appear there later, as
      # nothing checked it.
      #
      # === Parameters
      #
      # [file (CarrierWave::SanitizedFile)] the file to take on
      #
      def stage(file)
        @staged = true
        return @file = nil unless file.exists?

        with_callbacks(:stage, file) { @file = file }
      end

      def workfile_path(for_file=original_filename)
        File.join(CarrierWave.tmp_path, @cache_id, version_name.to_s, for_file)
      end

      attr_reader :original_filename

      def cache_id=(cache_id)
        raise CarrierWave::InvalidParameter, "invalid cache id" unless parse_cache_id(cache_id)
        @cache_id = cache_id
      end

      def original_filename=(filename)
        # A name of dots only is the cache directory or its parent, not a file in it
        if filename =~ CarrierWave::SanitizedFile.sanitize_regexp || filename =~ /\A\.+\z/
          raise CarrierWave::InvalidParameter, "invalid filename"
        end

        @original_filename = filename
      end

      def cache_storage
        # Falls back to this uploader's storage, which may not be the configured one
        @cache_storage ||= self.class.cache_storage&.new(self) || storage
      end

      # We can override the full_original_filename method in other modules
      def full_original_filename
        forcing_extension(original_filename)
      end

      # Extensions which name the encoding a web server sends the file with (gzip, br, zstd), not
      # its type: it answers a request for x.html with x.html.gz, served as x.html
      CONTENT_ENCODING_EXTENSIONS = %w[gz br zst].freeze

      # The types the file is served as by its name: that its extension names, and for a
      # precompressed file, that the name without the compression suffix names. A name without an
      # extension is taken as application/octet-stream, as one with an extension Marcel does not
      # know: a web server may send it without a type, leaving the browser to guess from the content
      def content_types_by_extension
        name = full_original_filename.to_s
        stripped = File.basename(name, ".*")
        types = [Marcel::MimeType.for(name: name)]
        types << Marcel::MimeType.for(name: stripped) if CONTENT_ENCODING_EXTENSIONS.include?(File.extname(name).delete_prefix(".").downcase) && !File.extname(stripped).empty?
        types
      end
    end # Cache
  end # Uploader
end # CarrierWave
