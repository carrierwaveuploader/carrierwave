require 'active_support'

module CarrierWave
  module Uploader
    module Dimension
      extend ActiveSupport::Concern

      included do
        before :stage, :refuse_dimension_check_of_direct_upload!
        before :stage, :check_dimensions!
        before :direct_upload, :refuse_direct_upload_of_dimension_check!
      end

      ##
      # Override this method in your uploader to provide a Range of width which
      # are allowed to be uploaded.
      # === Returns
      #
      # [NilClass, Range] a width range which are permitted to be uploaded
      #
      # === Examples
      #
      #     def width_range
      #       1000..2000
      #     end
      #
      def width_range; end

      ##
      # Override this method in your uploader to provide a Range of height which
      # are allowed to be uploaded.
      # === Returns
      #
      # [NilClass, Range] a height range which are permitted to be uploaded
      #
      # === Examples
      #
      #     def height_range
      #       1000..
      #     end
      #
      def height_range; end

    private

      def check_dimensions!(new_file)
        # NOTE: Skip the check for resized images
        return if version_name.present?
        return unless width_range || height_range

        unless respond_to?(:width) || respond_to?(:height)
          raise 'You need to include one of CarrierWave::MiniMagick, CarrierWave::RMagick, or CarrierWave::Vips to perform image dimension validation'
        end

        # The file is checked before it becomes this uploader's own, and the image is
        # read through the uploader, which answers for the file it has
        with_file(new_file) do
          if width_range&.begin && width < width_range.begin
            raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.min_width_error", :min_width => ActiveSupport::NumberHelper.number_to_delimited(width_range.begin))
          elsif width_range&.end && !width_range.cover?(width)
            raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.max_width_error", :max_width => ActiveSupport::NumberHelper.number_to_delimited(width_range.end))
          elsif height_range&.begin && height < height_range.begin
            raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.min_height_error", :min_height => ActiveSupport::NumberHelper.number_to_delimited(height_range.begin))
          elsif height_range&.end && !height_range.cover?(height)
            raise CarrierWave::IntegrityError, I18n.translate(:"errors.messages.max_height_error", :max_height => ActiveSupport::NumberHelper.number_to_delimited(height_range.end))
          end
        end
      end

      # The dimensions are read from the whole image, which a direct upload never hands to the application
      def refuse_direct_upload_of_dimension_check!(file)
        return unless width_range || height_range

        raise "#{file.filename.inspect} can't be uploaded directly, as #{self.class} checks the dimensions, which needs the whole image"
      end

      # A cache name is not tied to the uploader which handed it out, so a client can bring
      # a direct upload from any uploader offering one, which makes it a file to refuse
      def refuse_dimension_check_of_direct_upload!(new_file)
        return unless width_range || height_range
        return unless new_file.try(:direct_upload?)

        raise CarrierWave::IntegrityError
      end

    end # Dimension
  end # Uploader
end # CarrierWave
