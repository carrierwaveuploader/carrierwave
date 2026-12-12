module CarrierWave
  module Uploader
    module ExtensionAllowlist
      extend ActiveSupport::Concern

      included do
        before :cache, :check_extension_allowlist!
        after :retrieve_from_cache, :recheck_extension_allowlist!
      end

      ##
      # Override this method in your uploader to provide an allowlist of extensions which
      # are allowed to be uploaded. Compares the file's extension case insensitive.
      # Furthermore, not only strings but Regexp are allowed as well.
      #
      # When using a Regexp in the allowlist, `\A` and `\z` are automatically added to
      # the Regexp expression, also case insensitive.
      #
      # === Returns
      #
      # [NilClass, String, Regexp, Array[String, Regexp]] an allowlist of extensions which are allowed to be uploaded
      #
      # === Examples
      #
      #     def extension_allowlist
      #       %w(jpg jpeg gif png)
      #     end
      #
      # Basically the same, but using a Regexp:
      #
      #     def extension_allowlist
      #       [/jpe?g/, 'gif', 'png']
      #     end
      #
      def extension_allowlist
      end

    private

      # Checks a file which arrived in the cache without passing through #cache!, which is
      # what the mounted #{column}_cache= setter takes. What is checked is the file, as a
      # name is the file's own: an uploader which rewrites the bytes as it caches them, as
      # an encrypting one does, leaves the name it was given alone.
      def recheck_extension_allowlist!(*)
        # A cache entry which is gone holds nothing to check
        check_extension_allowlist!(file) unless blank?
      end

      def check_extension_allowlist!(new_file)
        allowlist = extension_allowlist
        if !allowlist && respond_to?(:extension_whitelist) && extension_whitelist
          CarrierWave.deprecator.warn "#extension_whitelist is deprecated, use #extension_allowlist instead." unless instance_variable_defined?(:@extension_whitelist_warned)
          @extension_whitelist_warned = true
          allowlist = extension_whitelist
        end

        return unless allowlist

        extension = new_file.extension.to_s
        if !allowlisted_extension?(allowlist, extension)
          # Look for whitelist first, then fallback to allowlist
          raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.extension_allowlist_error", extension: new_file.extension.inspect,
                                                            allowed_types: Array(allowlist).join(", "), default: :"errors.messages.extension_whitelist_error")
        end
      end

      def allowlisted_extension?(allowlist, extension)
        downcase_extension = extension.downcase
        Array(allowlist).any? do |item|
          item = Regexp.quote(item) if item.class != Regexp
          downcase_extension =~ /\A#{item}\z/i
        end
      end
    end # ExtensionAllowlist
  end # Uploader
end # CarrierWave
