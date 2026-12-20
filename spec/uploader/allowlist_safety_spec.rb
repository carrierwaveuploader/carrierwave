require 'spec_helper'

describe CarrierWave::Uploader do
  let(:uploader_class) { Class.new(CarrierWave::Uploader::Base) }
  let(:uploader) { uploader_class.new }
  let(:png_file) { File.open(file_path('landscape_copy.png')) }

  after { FileUtils.rm_rf(public_path) }

  describe '#cache!' do
    before do
      allow(CarrierWave).to receive(:generate_cache_id).and_return('1369894322-345-1234-2255')
    end

    context "with an allowlist which lets through a scriptable type" do
      it "refuses to go on while it does not name the type in full" do
        allow(uploader).to receive(:content_type_allowlist).and_return([%r{image/}])

        expect { uploader.cache!(png_file) }.to raise_error(CarrierWave::UnsafeAllowlistError, %r{lets image/svg\+xml through /image\\//.*#securing-uploads})
      end

      it "goes on with the type written out in full" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['image/png', 'image/svg+xml'])

        expect { uploader.cache!(png_file) }.not_to raise_error
      end
    end

    context "with allowlists which accept a name a web server serves as another type" do
      before { allow(uploader).to receive(:content_type_allowlist).and_return(['image/jpeg', 'image/png']) }

      it "refuses to go on" do
        expect { uploader.cache!(png_file) }.to raise_error(CarrierWave::UnsafeAllowlistError, %r{names such as x\.html\.jfif as image/jpeg})
      end

      it "refuses to go on when only an extension allowlist lets the extension through" do
        allow(uploader).to receive(:content_type_allowlist).and_return(nil)
        allow(uploader).to receive(:extension_allowlist).and_return([/jpe?g|jfif|png/])

        expect { uploader.cache!(png_file) }.to raise_error(CarrierWave::UnsafeAllowlistError, /x\.html\.jfif/)
      end

      it "goes on when extension_allowlist leaves the extension out" do
        allow(uploader).to receive(:extension_allowlist).and_return(%w(jpg jpeg png))

        expect { uploader.cache!(png_file) }.not_to raise_error
      end

      it "goes on when extension_allowlist names the extension in full" do
        allow(uploader).to receive(:extension_allowlist).and_return(%w(jpg jfif png))

        expect { uploader.cache!(png_file) }.not_to raise_error
      end

      it "goes on when the files are kept outside the directory the web server serves" do
        Dir.mktmpdir do |dir|
          allow(uploader).to receive(:root).and_return(dir)

          expect { uploader.cache!(png_file) }.not_to raise_error
        end
      end

      it "goes on with a storage which serves the type it was given" do
        uploader_class.storage :fog
        allow(uploader).to receive(:cache_storage).and_return(CarrierWave::Storage::File.new(uploader))

        expect { uploader.cache!(png_file) }.not_to raise_error
      end

      it "samples the types an allowlist commonly lets through" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['text/plain', 'image/png'])

        expect { uploader.cache!(png_file) }.to raise_error(CarrierWave::UnsafeAllowlistError, %r{names such as x\.html\.data as text/plain, which Apache serves})
      end

      it "samples audio/amr, which voice notes are recorded as" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['audio/amr', 'image/png'])

        expect { uploader.cache!(png_file) }.to raise_error(CarrierWave::UnsafeAllowlistError, %r{x\.html\.amr as audio/amr, which Apache serves})
      end

      it "names the web server which serves the sample as text/html" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['video/3gpp', 'image/png'])

        expect { uploader.cache!(png_file) }.to raise_error(CarrierWave::UnsafeAllowlistError, /x\.html\.3gp as video\/3gpp, which Apache on Debian serves/)
      end

      it "refuses to go on when the list admits any extension Marcel does not know" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['application/octet-stream', 'image/png'])

        expect { uploader.cache!(png_file) }.to raise_error(CarrierWave::UnsafeAllowlistError, /x\.shtml as application\/octet-stream, which nginx serves/)
      end

      it "goes on when told to accept such names" do
        uploader_class.dangerously_accept_names_served_by_another_extension = true

        expect { uploader.cache!(png_file) }.not_to raise_error
      end
    end

    it "goes on without an allowlist" do
      expect { uploader.cache!(png_file) }.not_to raise_error
    end
  end
end
