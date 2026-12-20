require 'spec_helper'

describe CarrierWave::Uploader do
  let(:uploader_class) { Class.new(CarrierWave::Uploader::Base) }
  let(:uploader) { uploader_class.new }
  let(:ruby_file) { File.open(file_path('ruby.gif')) }
  let(:png_file) { File.open(file_path('landscape_copy.png')) }
  let(:bork_file) { File.open(file_path('bork.txt')) }
  let(:test_file) { File.open(file_path('test.jpeg')) }

  before { uploader.instance_variable_set(:@content_type_denylist_warned, true) }
  after { FileUtils.rm_rf(public_path) }

  describe '#cache!' do
    before do
      allow(CarrierWave).to receive(:generate_cache_id).and_return('1369894322-345-1234-2255')
    end

    context "when there is no denylist" do
      it "does not raise an integrity error" do
        allow(uploader).to receive(:content_type_denylist).and_return(nil)

        expect { uploader.cache!(ruby_file) }.not_to raise_error
      end
    end

    context "when there is a denylist" do
      describe "deprecation" do
        before do
          allow(uploader).to receive(:content_type_denylist).and_return(['image/png'])
          uploader.remove_instance_variable(:@content_type_denylist_warned)
        end

        it "shows up" do
          expect(CarrierWave.deprecator).to receive(:warn).with('Use of #content_type_denylist is deprecated for the security reason, use #content_type_allowlist instead to explicitly state what are safe to accept')
          expect { uploader.cache!(ruby_file) }.to raise_error(CarrierWave::IntegrityError)
        end
      end

      context "when the denylist is an array of values" do
        it "does not raise an integrity error when the file has not a denylisted content type" do
          allow(uploader).to receive(:content_type_denylist).and_return(['image/gif'])

          expect { uploader.cache!(bork_file) }.not_to raise_error
        end

        it "raises an integrity error if the file has a denylisted content type" do
          allow(uploader).to receive(:content_type_denylist).and_return(['image/png'])

          expect { uploader.cache!(ruby_file) }.to raise_error(CarrierWave::IntegrityError, 'You are not allowed to upload image/png files')
        end

        it "accepts content types as regular expressions" do
          allow(uploader).to receive(:content_type_denylist).and_return([/image\//])

          expect { uploader.cache!(ruby_file) }.to raise_error(CarrierWave::IntegrityError)
        end

        it "properly escapes metacharacters" do
          allow(uploader).to receive(:content_type_denylist).and_return(['image/svg+xml'])

          sanitized_file = CarrierWave::SanitizedFile.new(ruby_file)
          allow(sanitized_file).to receive(:content_type).and_return('image/svg+xml')

          expect { uploader.send(:check_content_type_denylist!, sanitized_file) }.to raise_error(CarrierWave::IntegrityError)
        end

        it "matches anywhere in the string to be more restrictive" do
          allow(uploader).to receive(:content_type_denylist).and_return(['html'])

          sanitized_file = CarrierWave::SanitizedFile.new(ruby_file)
          allow(sanitized_file).to receive(:content_type).and_return('text/html')

          expect { uploader.send(:check_content_type_denylist!, sanitized_file) }.to raise_error(CarrierWave::IntegrityError)

          allow(sanitized_file).to receive(:content_type).and_return('application/html')

          expect { uploader.send(:check_content_type_denylist!, sanitized_file) }.to raise_error(CarrierWave::IntegrityError)
        end

        it "refuses a file whose extension names a denylisted type" do
          allow(uploader).to receive(:content_type_denylist).and_return(['image/svg+xml'])

          expect { uploader.cache!(stub_tempfile('bork.txt', 'image/png', 'x.svg')) }.to raise_error(CarrierWave::IntegrityError, %r{image/svg\+xml})
        end

        it "refuses a precompressed file which a web server serves in answer to a request for a denylisted type" do
          allow(uploader).to receive(:content_type_denylist).and_return(['text/html'])
          tempfile = Tempfile.new('x.html.gz')
          tempfile.binmode
          tempfile.write(Zlib.gzip('<script>alert(1)</script>'))
          tempfile.rewind
          allow(tempfile).to receive_messages(original_filename: 'x.html.gz', content_type: 'application/gzip')

          expect { uploader.cache!(tempfile) }.to raise_error(CarrierWave::IntegrityError, %r{text/html})
        end
      end

      context "when the denylist is a single value" do
        it "accepts a single content type string value" do
          allow(uploader).to receive(:content_type_denylist).and_return('image/gif')

          expect { uploader.cache!(png_file) }.not_to raise_error
        end

        it "accepts a single content type regular expression value" do
          allow(uploader).to receive(:content_type_denylist).and_return(/image\/gif/)

          expect { uploader.cache!(png_file) }.not_to raise_error
        end
      end
    end

    context "when there is a blacklist" do
      it "uses the blacklist but shows deprecation" do
        allow(uploader).to receive(:content_type_blacklist).and_return(['image/png'])

        expect(CarrierWave.deprecator).to receive(:warn).with('#content_type_blacklist is deprecated, use #content_type_denylist instead.')
        expect { uploader.cache!(ruby_file) }.to raise_error(CarrierWave::IntegrityError)
      end

      it "looks for content_type_denylist first for I18n translation" do
        allow(uploader).to receive(:content_type_denylist).and_return(['image/png'])

        change_locale_and_store_translations(:nl, :errors => {
          :messages => {
            :content_type_blacklist_error => "this will not be used",
            :content_type_denylist_error => "Het is niet toegestaan om %{content_type} bestanden te uploaden"
          }
        }) do
          expect { uploader.cache!(ruby_file) }.to raise_error(CarrierWave::IntegrityError, 'Het is niet toegestaan om image/png bestanden te uploaden')
        end
      end
    end
  end
end
