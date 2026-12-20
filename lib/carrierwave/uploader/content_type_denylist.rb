module CarrierWave
  module Uploader
    module ContentTypeDenylist
      extend ActiveSupport::Concern

      included do
        before :cache, :check_content_type_denylist!
        after :retrieve_from_cache, :recheck_content_type_denylist!
      end

      ##
      # Override this method in your uploader to provide a denylist of files content types
      # which are not allowed to be uploaded.
      # Not only strings but Regexp are allowed as well.
      #
      # === Returns
      #
      # [NilClass, String, Regexp, Array[String, Regexp]] a denylist of content types which are not allowed to be uploaded
      #
      # === Examples
      #
      #     def content_type_denylist
      #       %w(text/json application/json)
      #     end
      #
      # Basically the same, but using a Regexp:
      #
      #     def content_type_denylist
      #       [/(text|application)\/json/]
      #     end
      #
      def content_type_denylist
      end

    private

      # Checks a file which arrived in the cache without passing through #cache!, which is
      # what the mounted #{column}_cache= setter takes. What is checked is the uploader
      # rather than the bytes in the cache: an uploader which rewrites them as it caches
      # them, as an encrypting one does, answers for the content it put there.
      def recheck_content_type_denylist!(*)
        # A cache entry which is gone holds nothing to check
        check_content_type_denylist!(self) unless blank?
      end

      def check_content_type_denylist!(new_file)
        denylist = content_type_denylist
        if !denylist && respond_to?(:content_type_blacklist) && content_type_blacklist
          CarrierWave.deprecator.warn "#content_type_blacklist is deprecated, use #content_type_denylist instead." unless instance_variable_defined?(:@content_type_blacklist_warned)
          @content_type_blacklist_warned = true
          denylist = content_type_blacklist
        end

        return unless denylist

        CarrierWave.deprecator.warn "Use of #content_type_denylist is deprecated for the security reason, use #content_type_allowlist instead to explicitly state what are safe to accept" unless instance_variable_defined?(:@content_type_denylist_warned)
        @content_type_denylist_warned = true

        # A web server serves the file as the type its extension names
        content_types = [new_file.content_type, *content_types_by_extension].compact.uniq
        refused_type = content_types.find { |content_type| denylisted_content_type?(denylist, content_type) }
        if refused_type
          raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.content_type_denylist_error",
                                                            content_type: refused_type, default: :"errors.messages.content_type_blacklist_error")
        end
      end

      def denylisted_content_type?(denylist, content_type)
        Array(denylist).any? do |item|
          item = Regexp.quote(item) if item.class != Regexp
          content_type =~ /#{item}/
        end
      end

    end # ContentTypeDenylist
  end # Uploader
end # CarrierWave
