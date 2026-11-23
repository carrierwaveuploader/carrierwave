require 'active_support'

module CarrierWave
  module Uploader
    module FileSize
      extend ActiveSupport::Concern

      included do
        before :cache, :check_size!
        after :retrieve_from_cache, :recheck_size!
      end

      ##
      # Override this method in your uploader to provide a Range of Size which
      # are allowed to be uploaded.
      # === Returns
      #
      # [NilClass, Range] a size range (in bytes) which are permitted to be uploaded
      #
      # === Examples
      #
      #     def size_range
      #       3256...5748
      #     end
      #
      def size_range; end

    private

      # Checks a file which arrived in the cache without passing through #cache!, which is
      # what the mounted #{column}_cache= setter takes. What is checked is the uploader
      # rather than the bytes in the cache: an uploader which rewrites them as it caches
      # them, as an encrypting one does, answers for the content it put there.
      def recheck_size!(*)
        # A cache entry which is gone holds nothing to check
        check_size!(self) unless blank?
      end

      def check_size!(new_file)
        expected_size_range = size_range
        if expected_size_range.is_a?(::Range)
          size = new_file.size
          if size < expected_size_range.min
            raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.min_size_error", :min_size => ActiveSupport::NumberHelper.number_to_human_size(expected_size_range.min))
          elsif size > expected_size_range.max
            raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.max_size_error", :max_size => ActiveSupport::NumberHelper.number_to_human_size(expected_size_range.max))
          end
        end
      end

    end # FileSize
  end # Uploader
end # CarrierWave
