module CarrierWave
  ##
  # Adds CarrierWave's ImageMagick security policy to the one ImageMagick has.
  # See "ImageMagick security policy" in the README.
  #
  module ImageMagickPolicy
    DIRECTORY = File.expand_path("image_magick_policy", __dir__)

    class << self
      def apply
        return if trusted?

        @applied_before_rmagick = true unless defined?(::Magick)
        ENV["MAGICK_CONFIGURE_PATH"] = prepend_to(ENV["MAGICK_CONFIGURE_PATH"])
        # MiniMagick hands ImageMagick its cli_env over ENV, and Active Storage sets the path there
        if defined?(::MiniMagick) && ::MiniMagick.respond_to?(:cli_env=)
          path = ::MiniMagick.cli_env["MAGICK_CONFIGURE_PATH"] || ENV["MAGICK_CONFIGURE_PATH"]
          ::MiniMagick.cli_env = ::MiniMagick.cli_env.merge("MAGICK_CONFIGURE_PATH" => prepend_to(path))
        end
      end

      # RMagick reads the policy once, as it is loaded
      def apply_before_loading_rmagick
        return if trusted?
        if defined?(::Magick) && !@applied_before_rmagick
          raise "RMagick was loaded before CarrierWave could add its ImageMagick security policy. See https://github.com/carrierwaveuploader/carrierwave#rmagick-was-loaded-first"
        end

        apply
      end

    private

      def trusted?
        CarrierWave::Uploader::Base.dangerously_trust_image_magick_policy
      end

      def prepend_to(path)
        [DIRECTORY, *path.to_s.split(File::PATH_SEPARATOR)].uniq.reject(&:empty?).join(File::PATH_SEPARATOR)
      end
    end
  end
end
