module CarrierWave
  module Storage

    ##
    # This file serves mostly as a specification for Storage engines. There is no requirement
    # that storage engines must be a subclass of this class.
    #
    class Abstract

      attr_reader :uploader

      def initialize(uploader)
        @uploader = uploader
      end

      def identifier
        uploader.deduplicated_filename
      end

      def store!(file)
      end

      def retrieve!(identifier)
      end

      def cache!(new_file)
        raise NotImplementedError, "Need to implement #cache! if you want to use #{self.class.name} as a cache storage."
      end

      def retrieve_from_cache!(identifier)
        raise NotImplementedError, "Need to implement #retrieve_from_cache! if you want to use #{self.class.name} as a cache storage."
      end

      # Storage engines which defer writing to the cache have to flush it here
      def materialize_cache!(file)
        file
      end

      # Returns a CarrierWave::DirectUpload for a client to put a file at path itself. A storage
      # offering it also has to keep that URL from replacing the file, identify a file carrying
      # CarrierWave::Uploader::DirectUpload::CONTENT_TYPE from its bytes, and store it under the
      # identified type instead.
      def direct_upload(path, cache_name:)
        raise NotImplementedError, "Need to implement #direct_upload if you want to use #{self.class.name} for direct uploads."
      end

      def delete_dir!(path)
        raise NotImplementedError, "Need to implement #delete_dir! if you want to use #{self.class.name} as a cache storage."
      end

      def clean_cache!(seconds)
        raise NotImplementedError, "Need to implement #clean_cache! if you want to use #{self.class.name} as a cache storage."
      end
    end # Abstract
  end # Storage
end # CarrierWave
