module CarrierWave
  module Storage

    ##
    # Stores things using the "fog" gem.
    #
    # fog supports storing files with AWS, Google, Local and Rackspace
    #
    # You need to setup some options to configure your usage:
    #
    # [:fog_credentials]  host info and credentials for service
    # [:fog_directory]    specifies name of directory to store data in, assumed to already exist
    #
    # [:fog_attributes]                   (optional) additional attributes to set on files
    # [:fog_acl]                          (optional) overrides the ACL set on stored/copied files.
    #   When nil (default), ACL is derived from fog_public (:public attribute passed to fog).
    #   When false, no ACL is set at all (omits :public; use for buckets/containers with ACLs disabled).
    #   When a String, used as the explicit ACL value: passed as x-amz-acl for AWS
    #   (e.g. 'bucket-owner-full-control') or destination_predefined_acl for Google
    #   (e.g. 'bucketOwnerFullControl'). For store operations, pair with fog_attributes to
    #   set the provider-specific header.
    # [:fog_public]                       (optional) public readability, defaults to true
    # [:fog_authenticated_url_expiration] (optional) time (in seconds) that authenticated urls
    #   will be valid, when fog_public is false and provider is AWS or Google, defaults to 600
    # [:fog_use_ssl_for_aws]              (optional) #public_url will use https for the AWS generated URL]
    # [:fog_aws_accelerate]               (optional) #public_url will use s3-accelerate subdomain
    #   instead of s3, defaults to false
    # [:fog_aws_fips]                     (optional) #public_url will use s3-fips subdomain
    #   instead of s3, defaults to false
    #
    #
    # AWS credentials contain the following keys:
    #
    # [:aws_access_key_id]
    # [:aws_secret_access_key]
    # [:region]                 (optional) defaults to 'us-east-1'
    #   :region should be one of ['eu-west-1', 'us-east-1', 'ap-southeast-1', 'us-west-1', 'ap-northeast-1', 'eu-central-1']
    #
    #
    # Google credentials contain the following keys:
    # [:google_storage_access_key_id]
    # [:google_storage_secret_access_key]
    #
    #
    # Local credentials contain the following keys:
    #
    # [:local_root]             local path to files
    #
    #
    # Rackspace credentials contain the following keys:
    #
    # [:rackspace_username]
    # [:rackspace_api_key]
    #
    #
    # A full example with AWS credentials:
    #     CarrierWave.configure do |config|
    #       config.fog_credentials = {
    #         :aws_access_key_id => 'xxxxxx',
    #         :aws_secret_access_key => 'yyyyyy',
    #         :provider => 'AWS'
    #       }
    #       config.fog_directory = 'directoryname'
    #       config.fog_public = true
    #     end
    #
    class Fog < Abstract
      class << self
        def connection_cache
          @connection_cache ||= {}
        end

        def eager_load
          # see #1198. This will hopefully no longer be necessary in future release of fog
          fog_credentials = CarrierWave::Uploader::Base.fog_credentials
          if fog_credentials.present?
            CarrierWave::Storage::Fog.connection_cache[fog_credentials] ||= ::Fog::Storage.new(fog_credentials)
          end
        end
      end

      ##
      # Store a file
      #
      # === Parameters
      #
      # [file (CarrierWave::SanitizedFile)] the file to store
      #
      # === Returns
      #
      # [CarrierWave::Storage::Fog::File] the stored file
      #
      def store!(file)
        f = CarrierWave::Storage::Fog::File.new(uploader, self, uploader.store_path)
        f.store(file)
        f
      end

      ##
      # Retrieve a file
      #
      # === Parameters
      #
      # [identifier (String)] unique identifier for file
      #
      # === Returns
      #
      # [CarrierWave::Storage::Fog::File] the stored file
      #
      def retrieve!(identifier)
        CarrierWave::Storage::Fog::File.new(uploader, self, uploader.store_path(identifier))
      end

      ##
      # Stages given file to be cached, deferring the upload until #materialize_cache!,
      # as a cached file usually goes straight to the store within the same request.
      #
      # === Parameters
      #
      # [new_file (File, IOString, Tempfile)] any kind of file object
      #
      # === Returns
      #
      # [CarrierWave::SanitizedFile] the staged file
      #   or
      # [CarrierWave::Storage::Fog::File] the uploaded file, with cache_only
      #
      def cache!(new_file)
        # With cache_only there's no store to move to, so the cache is the final location
        return upload_to_cache(new_file) if uploader.cache_only

        local_storage.cache!(new_file)
      end

      ##
      # Uploads the staged file to the cache directory.
      #
      # === Parameters
      #
      # [file (CarrierWave::SanitizedFile)] the staged file
      #
      # === Returns
      #
      # [CarrierWave::Storage::Fog::File] the uploaded file
      #
      def materialize_cache!(file)
        return file if file.is_a?(CarrierWave::Storage::Fog::File)

        upload_to_cache(file).tap do
          file.delete
          local_storage.delete_dir!(uploader.cache_path(nil))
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
      def retrieve_from_cache!(identifier)
        CarrierWave::Storage::Fog::File.new(uploader, self, uploader.cache_path(identifier))
      end

      ##
      # Deletes a cache dir
      #
      def delete_dir!(path)
        # Only the local cache has dirs, as there's no such things as 'empty directory'
        local_storage.delete_dir!(path)
      end

      ##
      # Returns what a client needs to PUT the file into the cache itself, without the
      # bytes passing through the application.
      #
      def direct_upload(path, cache_name:)
        # Nothing sees what the client sends, so the file says as much until it has been
        # read: a type of its own, which no browser renders, and which tells the uploader
        # taking the file up that what it holds has not been looked at. It is served as an
        # attachment as well, should it be fetched before then.
        headers = {
          'Content-Type' => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE,
          'Content-Disposition' => 'attachment'
        }.merge(no_overwrite_header)
        expires_at = ::Fog::Time.now.since(uploader.direct_upload_expiration)
        # fog writes into the hash it signs
        url = connection.put_object_url(uploader.fog_directory, path, expires_at, headers.dup)

        CarrierWave::DirectUpload.new(url: url, headers: headers, cache_name: cache_name)
      end

      def clean_cache!(seconds)
        local_storage.clean_cache!(seconds)
        directory = connection.directories.new(fog_public_attrs.merge(:key => uploader.fog_directory))
        prefix = "#{uploader.cache_dir.to_s.chomp('/')}/"
        # A direct upload deleted while its url is good could be created again through it,
        # and a listing does not say which files are direct uploads
        seconds = [seconds, uploader.direct_upload_expiration].max
        directory.files.all(:prefix => prefix).each do |file|
          # the prefix is checked again, as some providers may not honor it when listing
          next unless file.key.start_with?(prefix)

          time = uploader.parse_cache_id(file.key.delete_prefix(prefix).split('/').first)
          next unless time
          file.destroy if time < (Time.now.utc - seconds)
        end
      end

      def fog_public_attrs
        uploader.fog_acl.nil? ? { :public => uploader.fog_public } : {}
      end

      def connection
        @connection ||= begin
          options = credentials = uploader.fog_credentials
          self.class.connection_cache[credentials] ||= ::Fog::Storage.new(options)
        end
      end

      class File
        DEFAULT_S3_REGION = 'us-east-1'.freeze
        # The furthest into a file a magic lookup can ask to see
        MAGIC_SAMPLE_SIZE = 64 * 1024

        include CarrierWave::Utilities::Uri
        include CarrierWave::Utilities::FileName
        include CarrierWave::Utilities::ContentType

        ##
        # Current local path to file
        #
        # === Returns
        #
        # [String] a path to file
        #
        attr_reader :path

        ##
        # Return all attributes from file
        #
        # === Returns
        #
        # [Hash] attributes from file
        #
        def attributes
          file.attributes
        end

        ##
        # Return a temporary authenticated url to a private file, if available
        # Only supported for AWS, Rackspace, Google, AzureRM and Aliyun providers
        #
        # === Returns
        #
        # [String] temporary authenticated url
        #   or
        # [NilClass] no authenticated url available
        #
        def authenticated_url(options = {})
          if ['AWS', 'Google', 'Rackspace', 'OpenStack', 'AzureRM', 'Aliyun', 'backblaze'].include?(fog_provider)
            # avoid a get by using local references
            local_directory = connection.directories.new(:key => @uploader.fog_directory)
            local_file = local_directory.files.new(:key => path)
            expire_at = options[:expire_at] || ::Fog::Time.now.since(@uploader.fog_authenticated_url_expiration.to_i)
            case fog_provider
            when 'AWS', 'Google'
              # Older versions of fog-google do not support options as a parameter
              if url_options_supported?(local_file)
                local_file.url(expire_at, options)
              else
                warn "Options hash not supported in #{local_file.class}. You may need to upgrade your Fog provider."
                local_file.url(expire_at)
              end
            when 'Rackspace', 'OpenStack'
              connection.get_object_https_url(@uploader.fog_directory, path, expire_at, options)
            when 'Aliyun'
              expire_at -= Time.now
              local_file.url(expire_at)
            else
              local_file.url(expire_at)
            end
          end
        end

        ##
        # Lookup value for file content-type header
        #
        # === Returns
        #
        # [String] value of content-type
        #
        def content_type
          @content_type || (identified_content_type if direct_upload?) || file.try(:content_type)
        end

        ##
        # Whether the file is one a client put here itself, which nothing has read.
        #
        def direct_upload?
          file.try(:content_type) == CarrierWave::Uploader::DirectUpload::CONTENT_TYPE
        end

        ##
        # What the file is, identified as CarrierWave::SanitizedFile does, from the start
        # of it rather than fetched whole.
        #
        # === Returns
        #
        # [String] the content type identified, if the bytes identify one
        #
        def identified_content_type
          return @identified_content_type if defined?(@identified_content_type)

          @sample = read_prefix(MAGIC_SAMPLE_SIZE).to_s
          @identified_content_type = identify_content_type(StringIO.new(@sample), path) unless @sample.empty?
        end

        ##
        # Set non-default content-type header (default is file.content_type)
        #
        # === Returns
        #
        # [String] returns new content type value
        #
        def content_type=(new_content_type)
          @content_type = new_content_type
        end

        ##
        # Remove the file from service
        #
        # === Returns
        #
        # [Boolean] true for success or raises error
        #
        def delete
          # While its url is good, deleting a direct upload would let the url create it again,
          # with bytes nothing has checked, so it stays until the cache is cleaned
          return false if cached? && direct_upload?

          # avoid a get by just using local reference
          directory.files.new(:key => path).destroy.tap do |result|
            @file = nil if result
          end
        end

        ##
        # deprecated: All attributes from file (includes headers)
        #
        # === Returns
        #
        # [Hash] attributes from file
        #
        def headers
          location = caller.first
          warning = "[yellow][WARN] headers is deprecated, use attributes instead[/]"
          warning << " [light_black](#{location})[/]"
          Formatador.display_line(warning)
          attributes
        end

        def initialize(uploader, base, path)
          @uploader, @base, @path, @content_type = uploader, base, path, nil
        end

        ##
        # Read content of file from service
        #
        # === Returns
        #
        # [String] contents of file
        def read
          file_body = file&.body

          return if file_body.nil?
          return file_body unless file_body.is_a?(::File)

          # Fog::Storage::XXX::File#body could return the source file which was uploaded to the remote server.
          return read_source_file if ::File.exist?(file_body.path)

          # If the source file doesn't exist, the remote content is read
          remove_instance_variable(:@file)
          file.body
        end

        ##
        # Return size of file body
        #
        # === Returns
        #
        # [Integer] size of file body
        #
        def size
          file&.content_length || 0
        end

        ##
        # === Returns
        #
        # [Boolean] whether the file is non-existent or empty
        #
        def empty?
          !exists? || size.zero?
        end

        ##
        # Check if the file exists on the remote service
        #
        # === Returns
        #
        # [Boolean] true if file exists or false
        def exists?
          !!file
        end

        ##
        # Write file to service
        #
        # === Returns
        #
        # [Boolean] true on success or raises error
        def store(new_file)
          if new_file.is_a?(self.class)
            new_file.copy_to(path)
            verify_copy_of!(new_file) if new_file.direct_upload?
          else
            fog_file = new_file.to_file
            @content_type ||= new_file.content_type
            @file = directory.files.create(fog_public_attrs.merge(
              :body         => fog_file || new_file.read,
              :content_type => @content_type,
              :key          => path
            ).merge(@uploader.fog_attributes))
            fog_file.close if fog_file && !fog_file.closed?
          end
          true
        end

        ##
        # Return a url to a public file, if available
        #
        # === Returns
        #
        # [String] public url
        #   or
        # [NilClass] no public url available
        #
        def public_url
          encoded_path = encode_path(path)
          if (host = @uploader.asset_host)
            if host.respond_to? :call
              "#{host.call(self)}/#{encoded_path}"
            else
              "#{host}/#{encoded_path}"
            end
          else
            # AWS/Google optimized for speed over correctness
            case fog_provider
            when 'AWS'
              # check if some endpoint is set in fog_credentials
              if @uploader.fog_credentials.has_key?(:endpoint)
                raise 'fog_aws_fips = true is incompatible with :endpoint, as FIPS endpoints do not support path-style URLs.' if @uploader.fog_aws_fips
                "#{@uploader.fog_credentials[:endpoint]}/#{@uploader.fog_directory}/#{encoded_path}"
              else
                protocol = @uploader.fog_use_ssl_for_aws ? "https" : "http"

                subdomain_regex = /^(?:[a-z]|\d(?!\d{0,2}(?:\d{1,3}){3}$))(?:[a-z0-9\.]|(?![\-])|\-(?![\.])){1,61}[a-z0-9]$/
                # To use the virtual-hosted style, the bucket name needs to be representable as a subdomain
                use_virtual_hosted_style = @uploader.fog_directory.to_s =~ subdomain_regex && !(protocol == 'https' && @uploader.fog_directory =~ /\./)

                region = @uploader.fog_credentials[:region].to_s
                regional_host = 's3.amazonaws.com' # used for DEFAULT_S3_REGION or no region set
                if @uploader.fog_aws_fips
                  regional_host = "s3-fips.#{region}.amazonaws.com" # https://aws.amazon.com/compliance/fips/
                elsif ![DEFAULT_S3_REGION, ''].include?(region)
                  regional_host = "s3.#{region}.amazonaws.com"
                end

                if use_virtual_hosted_style
                  regional_host = 's3-accelerate.amazonaws.com' if @uploader.fog_aws_accelerate
                  "#{protocol}://#{@uploader.fog_directory}.#{regional_host}/#{encoded_path}"
                else # directory is not a valid subdomain, so use path style for access
                  raise 'FIPS Endpoints can only be used with Virtual Hosted-Style addressing.' if @uploader.fog_aws_fips
                  "#{protocol}://#{regional_host}/#{@uploader.fog_directory}/#{encoded_path}"
                end
              end
            when 'Google'
              # https://cloud.google.com/storage/docs/access-public-data
              "https://storage.googleapis.com/#{@uploader.fog_directory}/#{encoded_path}"
            else
              # avoid a get by just using local reference
              directory.files.new(:key => path).public_url
            end
          end
        end

        ##
        # Return url to file, if available
        #
        # === Returns
        #
        # [String] url
        #   or
        # [NilClass] no url available
        #
        def url(options = {})
          if !@uploader.fog_public
            authenticated_url(options)
          else
            public_url
          end
        end

        ##
        # Return file name, if available
        #
        # === Returns
        #
        # [String] file name
        #   or
        # [NilClass] no file name available
        #
        def filename(options = {})
          return unless (file_url = url(options))
          decode_path(file_url.split('?').first).gsub(/.*\/(.*?$)/, '\1')
        end

        ##
        # Creates a copy of this file and returns it. Copying to where the file already is
        # leaves it alone, as S3 refuses a copy onto the same key.
        #
        # === Parameters
        #
        # [new_path (String)] The path where the file should be copied to.
        #
        # === Returns
        #
        # @return [CarrierWave::Storage::Fog::File] the location where the file will be stored.
        #
        def copy_to(new_path)
          file.copy(@uploader.fog_directory, new_path, copy_options) unless new_path == path
          CarrierWave::Storage::Fog::File.new(@uploader, @base, new_path)
        end

        ##
        # Return the local file
        #
        # === Returns
        #
        # [File] The local file as Ruby's File class
        #   or
        # [NilClass] When there's no file, or the file is remotely stored
        #
        def to_file
          return nil unless file.body.is_a? ::File

          if file.body.closed?
            ::File.open(file.body.path) # Reopen if it's already closed
          else
            file.body
          end
        end

      protected

        # The start of the file which its type was identified from
        def identified_sample
          identified_content_type
          @sample.to_s
        end

      private

        ##
        # connection to service
        #
        # === Returns
        #
        # [Fog::#{provider}::Storage] connection to service
        #
        def connection
          @base.connection
        end

        ##
        # local reference to directory containing file
        #
        # === Returns
        #
        # [Fog::#{provider}::Directory] containing directory
        #
        def directory
          @directory ||= connection.directories.new(fog_public_attrs.merge(:key => @uploader.fog_directory))
        end

        ##
        # lookup file
        #
        # === Returns
        #
        # [Fog::#{provider}::File] file data from remote service
        #
        def file
          return @file if defined?(@file)

          @file = directory.files.head(path)
        end

        def copy_options
          options = {}
          options.merge!(acl_header) if acl_header.present?
          options[google_json? ? :content_type : 'Content-Type'] ||= content_type if content_type
          options.merge!(replace_metadata_header)
          options.merge(@uploader.fog_attributes)
        end

        # S3 and Google's XML API otherwise keep the source's metadata and ignore the given one
        def replace_metadata_header
          case fog_provider
          when 'AWS'
            { 'x-amz-metadata-directive' => 'REPLACE' }
          when 'Google'
            google_json? ? {} : { 'x-goog-metadata-directive' => 'REPLACE' }
          else
            {}
          end
        end

        def google_json?
          # Fog picks the XML API when given HMAC keys, and the JSON API otherwise
          fog_provider == 'Google' && !connection.class.name.to_s.include?('XML')
        end

        def acl_header
          fog_acl = @uploader.fog_acl
          return {} if fog_acl == false

          case fog_provider
          when 'AWS'
            acl_value = fog_acl || (@uploader.fog_public ? 'public-read' : 'private')
            { 'x-amz-acl' => acl_value }
          when "Google"
            if fog_acl
              { destination_predefined_acl: fog_acl }
            else
              @uploader.fog_public ? { destination_predefined_acl: "publicRead" } : {}
            end
          else
            {}
          end
        end

        def fog_provider
          @uploader.fog_credentials[:provider].to_s
        end

        def fog_public_attrs
          @uploader.fog_acl.nil? ? { :public => @uploader.fog_public } : {}
        end

        def cached?
          path.start_with?("#{@uploader.cache_dir.to_s.chomp('/')}/")
        end

        # A client holding a direct upload's url can put other bytes at its key once the key
        # is free again, which a copy made after the check would take up. The copy has to
        # read as what was checked: the same size, and the same start, which is all the
        # type was identified from.
        def verify_copy_of!(checked)
          return if size == checked.size && read_prefix(MAGIC_SAMPLE_SIZE).to_s == checked.identified_sample

          delete
          raise CarrierWave::IntegrityError
        end

        def read_prefix(length)
          # No file satisfies a range of an empty one
          return if size.zero?

          case fog_provider
          when 'AWS', 'Google'
            range = { 'Range' => "bytes=0-#{length - 1}" }
            # Google's JSON API takes headers only inside its request options
            options = google_json? ? { header: range } : range
            sample = ''.b
            # Google's XML File#body fetches the whole file again
            directory.files.get(path, options) { |chunk, *| sample << chunk.b }
            sample[0, length]
          end
        end

        def read_source_file
          source_file = to_file
          return unless source_file

          begin
            source_file.read
          ensure
            source_file.close
          end
        end

        def url_options_supported?(local_file)
          parameters = local_file.method(:url).parameters
          parameters.count == 2 && parameters[1].include?(:options)
        end
      end

    private

      # Lets a direct upload URL create the file but not replace it, on a service which
      # signs the condition into the URL
      def no_overwrite_header
        case uploader.fog_credentials[:provider].to_s
        when 'AWS'
          # Signature Version 2 does not sign If-None-Match. The connection is asked, as
          # fog also takes the version from Fog.credentials.
          return { 'If-None-Match' => '*' } if connection.instance_variable_get(:@signature_version) == 4
        when 'Google'
          return { 'x-goog-if-generation-match' => '0' }
        end
        raise NotImplementedError, "Direct uploads need AWS with Signature Version 4 or Google, as no other URL can be kept from replacing the file."
      end

      def upload_to_cache(new_file)
        f = CarrierWave::Storage::Fog::File.new(uploader, self, uploader.cache_path)
        f.store(new_file)
        f
      end

      def local_storage
        @local_storage ||= CarrierWave::Storage::File.new(uploader)
      end

    end # Fog

  end # Storage
end # CarrierWave
