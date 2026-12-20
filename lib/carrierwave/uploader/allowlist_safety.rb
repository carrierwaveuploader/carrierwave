module CarrierWave
  module Uploader
    ##
    # Checks that the allowlists do not let through, without saying so, a file which a web
    # server may serve as a document running scripts.
    #
    module AllowlistSafety
      extend ActiveSupport::Concern

      # Types which a browser runs scripts in when it opens the file as a document. There are
      # more, such as any ending in +xml, so these only sample what a list lets through
      SCRIPTABLE_DOCUMENT_TYPES = %w[text/html application/xhtml+xml image/svg+xml text/xml application/xml].freeze
      # Names which a web server serves as text/html while CarrierWave takes them as another
      # type, with the server, one for each type an allowlist commonly lets through. Apache takes
      # the type from the last extension it knows, and these extensions are not in its mime.types,
      # or in Debian's /etc/mime.types which Apache uses there. nginx knows .shtml, which Marcel
      # does not. They only sample what a list lets through: other names may be served as
      # text/html all the same
      SAMPLE_NAMES_SERVED_AS_HTML = {
        "x.shtml" => "nginx", # application/octet-stream, which Marcel takes any extension it does not know as
        "x.html.jfif" => "Apache", # image/jpeg
        "x.html.jp2" => "Apache", # image/jp2
        "x.html.dib" => "Apache", # image/bmp
        "x.html.data" => "Apache", # text/plain
        "x.html.m4b" => "Apache", # audio/mp4
        "x.html.amr" => "Apache", # audio/amr
        "x.html.m2a" => "Apache on Debian", # audio/mpeg
        "x.html.mp4v" => "Apache on Debian", # video/mp4
        "x.html.3gp" => "Apache on Debian", # video/3gpp
        "x.html.xld" => "Apache", # application/vnd.ms-excel
        "x.html.ppa" => "Apache", # application/vnd.ms-powerpoint
        "x.html.zipx" => "Apache" # application/zip
      }.freeze
      # What to read about closing what a list lets through
      SECURING_UPLOADS = "https://github.com/carrierwaveuploader/carrierwave#securing-uploads".freeze

      # What has been warned about, so that each is warned about once
      @warned = {}
      class << self
        attr_reader :warned
      end

      included do
        before :cache, :check_allowlist_safety!
      end

    private

      # CarrierWave 4.0 refuses to go on instead of warning
      def check_allowlist_safety!(_new_file)
        allowlist_hazards.each do |hazard|
          next if AllowlistSafety.warned[hazard]

          AllowlistSafety.warned[hazard] = true
          warn "CarrierWave: #{hazard}"
        end
      end

      # What the allowlists let through without saying so, with where to fix each
      def allowlist_hazards
        content_types = list_from(:content_type_allowlist, :content_type_whitelist)
        extensions = list_from(:extension_allowlist, :extension_whitelist)
        hazards = loosely_admitted_scriptable_types(content_types).map do |content_type, item|
          "#{allowlist_owner(:content_type_allowlist, :content_type_whitelist)} lets #{content_type} through #{item.inspect}, " \
            "in which a browser runs scripts."
        end
        name = accepted_sample_names_served_as_html(content_types, extensions).first
        if name
          hazards << "#{allowlist_owner(:extension_allowlist, :extension_whitelist, :content_type_allowlist, :content_type_whitelist)} " \
                       "accepts names such as #{name} as #{Marcel::MimeType.for(name: name)}, which #{SAMPLE_NAMES_SERVED_AS_HTML[name]} serves as text/html."
        end
        hazards.map { |hazard| "#{hazard} See #{SECURING_UPLOADS}" }
      end

      # The scriptable types which the list admits through an entry not naming them in full
      def loosely_admitted_scriptable_types(content_types)
        return {} unless content_types

        SCRIPTABLE_DOCUMENT_TYPES.each_with_object({}) do |content_type, admitted|
          next if Array(content_types).include?(content_type)

          item = Array(content_types).find { |entry| allowlisted_content_type?(entry, content_type) }
          admitted[content_type] = item if item
        end
      end

      # The sample names which the lists accept without naming their extension, when the files
      # are kept where the web server serves them by name: file storage under the public
      # directory the framework integration sets CarrierWave.root to
      def accepted_sample_names_served_as_html(content_types, extensions)
        return [] unless content_types || extensions
        return [] if dangerously_accept_names_served_by_another_extension
        return [] unless storage.is_a?(CarrierWave::Storage::File) && CarrierWave.root &&
                         File.expand_path(root.to_s) == File.expand_path(CarrierWave.root.to_s)

        denied_extensions = list_from(:extension_denylist, :extension_blacklist)
        SAMPLE_NAMES_SERVED_AS_HTML.keys.select do |name|
          extension = File.extname(name).delete_prefix(".")
          next false if content_types && !allowlisted_content_type?(content_types, Marcel::MimeType.for(name: name))
          next false if denied_extensions && denylisted_extension?(denied_extensions, extension)

          # An extension written out in full is taken as meant
          !extensions || (allowlisted_extension?(extensions, extension) && Array(extensions).none? { |item| item.is_a?(String) && item.casecmp?(extension) })
        end
      end

      # The list the first of the methods gives, taking the deprecated names as well
      def list_from(*names)
        names.each do |name|
          list = respond_to?(name, true) && send(name)
          return list if list
        end
        nil
      end

      # Where the list is defined, which is where it is to be fixed
      def allowlist_owner(*names)
        method(names.find { |name| respond_to?(name, true) && send(name) }).owner
      end
    end # AllowlistSafety
  end # Uploader
end # CarrierWave
