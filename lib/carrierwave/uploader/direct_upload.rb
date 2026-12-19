module CarrierWave
  module Uploader
    module DirectUpload
      extend ActiveSupport::Concern

      include CarrierWave::Uploader::Callbacks
      include CarrierWave::Uploader::Configuration
      include CarrierWave::Uploader::Cache

      # What a direct upload is stored as until something has read it. A type of its own,
      # rather than a lie about the content, so that the uploader taking the file up knows
      # to identify the bytes. It is a request to look, never a permission: a file which
      # claims it by another route is checked more closely, not less.
      CONTENT_TYPE = 'application/x-carrierwave-direct-upload'.freeze

      ##
      # Returns what a client needs to put a file into the cache itself, without the
      # bytes passing through the application. Assign the returned #cache_name to
      # #{column}_cache once the client is done, as with any cached file.
      #
      # === Parameters
      #
      # [filename (String)] the name the file is to be cached under
      #
      # === Returns
      #
      # [CarrierWave::DirectUpload] where and how to upload, and the name to hand back.
      #                             Its headers are all to be sent as given, as the signature
      #                             covers them. A name this uploader would refuse to store
      #                             carries the refusal instead, for the client to be told
      #                             rather than for the application to catch.
      #
      def direct_upload(filename:)
        raise CarrierWave::InvalidParameter, "invalid filename" if filename.blank?

        file = CarrierWave::SanitizedFile.new(filename)

        upload = nil
        with_callbacks(:direct_upload, file) do
          self.cache_id = CarrierWave.generate_cache_id
          self.original_filename = file.filename
          upload = cache_storage.direct_upload(cache_path, cache_name: cache_name)
        end
        upload
      rescue CarrierWave::IntegrityError => e
        # The answer to a request the client made is an answer, not an exception the
        # application has to turn into one
        ::CarrierWave::DirectUpload.new(error: e.message)
      end
    end # DirectUpload
  end # Uploader
end # CarrierWave
