require 'spec_helper'

describe CarrierWave::Uploader, :allowlist_warning do
  let(:uploader_class) { Class.new(CarrierWave::Uploader::Base) }
  let(:uploader) { uploader_class.new }
  let(:png_file) { File.open(file_path('landscape_copy.png')) }

  after { FileUtils.rm_rf(public_path) }

  describe '#cache!' do
    before do
      allow(CarrierWave).to receive(:generate_cache_id).and_return('1369894322-345-1234-2255')
    end

    context "with an allowlist which lets through a scriptable type" do
      it "warns once while it does not name the type in full" do
        allow(uploader).to receive(:content_type_allowlist).and_return([%r{image/}])

        expect { uploader.cache!(png_file) }.to output(%r{lets image/svg\+xml through /image\\//.*#securing-uploads}).to_stderr
        expect { uploader.cache!(png_file) }.not_to output.to_stderr
      end

      it "does not warn with the type written out in full" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['image/png', 'image/svg+xml'])

        expect { uploader.cache!(png_file) }.not_to output.to_stderr
      end
    end

    context "with allowlists which accept a name a web server serves as another type" do
      before { allow(uploader).to receive(:content_type_allowlist).and_return(['image/jpeg', 'image/png']) }

      it "warns" do
        expect { uploader.cache!(png_file) }.to output(%r{names such as x\.html\.jfif as image/jpeg}).to_stderr
      end

      it "warns when only an extension allowlist lets the extension through" do
        allow(uploader).to receive(:content_type_allowlist).and_return(nil)
        allow(uploader).to receive(:extension_allowlist).and_return([/jpe?g|jfif|png/])

        expect { uploader.cache!(png_file) }.to output(/x\.html\.jfif/).to_stderr
      end

      it "does not warn when extension_allowlist leaves the extension out" do
        allow(uploader).to receive(:extension_allowlist).and_return(%w(jpg jpeg png))

        expect { uploader.cache!(png_file) }.not_to output.to_stderr
      end

      it "does not warn when extension_allowlist names the extension in full" do
        allow(uploader).to receive(:extension_allowlist).and_return(%w(jpg jfif png))

        expect { uploader.cache!(png_file) }.not_to output.to_stderr
      end

      it "does not warn when the files are kept outside the directory the web server serves" do
        Dir.mktmpdir do |dir|
          allow(uploader).to receive(:root).and_return(dir)

          expect { uploader.cache!(png_file) }.not_to output.to_stderr
        end
      end

      it "does not warn with a storage which serves the type it was given" do
        uploader_class.storage :fog
        allow(uploader).to receive(:cache_storage).and_return(CarrierWave::Storage::File.new(uploader))

        expect { uploader.cache!(png_file) }.not_to output.to_stderr
      end

      it "samples the types an allowlist commonly lets through" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['text/plain', 'image/png'])

        expect { uploader.cache!(png_file) }.to output(%r{names such as x\.html\.data as text/plain, which Apache serves}).to_stderr
      end

      it "samples audio/amr, which voice notes are recorded as" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['audio/amr', 'image/png'])

        expect { uploader.cache!(png_file) }.to output(%r{x\.html\.amr as audio/amr, which Apache serves}).to_stderr
      end

      it "names the web server which serves the sample as text/html" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['video/3gpp', 'image/png'])

        expect { uploader.cache!(png_file) }.to output(/x\.html\.3gp as video\/3gpp, which Apache on Debian serves/).to_stderr
      end

      it "warns when the list admits any extension Marcel does not know" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['application/octet-stream', 'image/png'])

        expect { uploader.cache!(png_file) }.to output(/x\.shtml as application\/octet-stream, which nginx serves/).to_stderr
      end

      it "does not warn when told to accept such names" do
        uploader_class.dangerously_accept_names_served_by_another_extension = true

        expect { uploader.cache!(png_file) }.not_to output.to_stderr
      end
    end

    it "does not warn without an allowlist" do
      expect { uploader.cache!(png_file) }.not_to output.to_stderr
    end
  end
end
