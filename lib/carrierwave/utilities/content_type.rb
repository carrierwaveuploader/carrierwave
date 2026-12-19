require 'marcel'

module CarrierWave
  module Utilities
    module ContentType

    private

      ##
      # What the bytes say the file is, or the type its path names when that is a kind
      # of it, as an SVG is a kind of XML
      #
      def identify_content_type(io, path)
        mimetype_by_magic = Marcel::Magic.by_magic(io)
        return nil if mimetype_by_magic.nil?

        mimetype_by_path = Marcel::Magic.by_path(path)
        if mimetype_by_path&.child_of?(mimetype_by_magic.type)
          mimetype_by_path.type
        else
          mimetype_by_magic.type
        end
      end
    end
  end
end
