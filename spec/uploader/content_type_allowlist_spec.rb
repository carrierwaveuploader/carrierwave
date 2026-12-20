require 'spec_helper'

describe CarrierWave::Uploader do
  let(:uploader_class) { Class.new(CarrierWave::Uploader::Base) }
  let(:uploader) { uploader_class.new }
  let(:ruby_file) { File.open(file_path('ruby.gif')) }
  let(:bork_file) { File.open(file_path('bork.txt')) }
  let(:vector_file) { File.open(file_path('ruby.svg')) }
  let(:png_file) { File.open(file_path('landscape_copy.png')) }

  after { FileUtils.rm_rf(public_path) }

  describe '#cache!' do
    before do
      allow(CarrierWave).to receive(:generate_cache_id).and_return('1369894322-345-1234-2255')
    end

    context "when there is no allowlist" do
      it "does not raise an integrity error" do
        allow(uploader).to receive(:content_type_allowlist).and_return(nil)

        expect { uploader.cache!(ruby_file) }.not_to raise_error
      end
    end

    context "when there is an allowlist" do
      context "when the allowlist is an array of values" do
        it "does not raise an integrity error when the file has an allowlisted content type" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['image/png'])

          expect { uploader.cache!(png_file) }.not_to raise_error
        end

        it "accepts content types with a + symbol" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['image/svg+xml'])

          expect { uploader.cache!(vector_file) }.not_to raise_error
        end

        it "accepts a list of content types with mixed regular expressions and strings" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['application/pdf', %r{image/(png|gif)}])

          expect { uploader.cache!(ruby_file) }.not_to raise_error
        end

        it "raises an integrity error the file has not an allowlisted content type" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['image/gif'])

          expect { uploader.cache!(bork_file) }.to raise_error(CarrierWave::IntegrityError)
        end

        it "accepts content types as regular expressions" do
          allow(uploader).to receive(:content_type_allowlist).and_return([%r{image/(png|gif)}])

          expect { uploader.cache!(bork_file) }.to raise_error(CarrierWave::IntegrityError)
        end

        it "raises an integrity error which lists the allowed content types" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['image/gif', 'image/jpg'])

          expect { uploader.cache!(bork_file) }.to raise_error(CarrierWave::IntegrityError, %r{(?:image/gif|image/jpg)})
        end
      end

      context "when the allowlist is a single value" do
        let(:test_file) { File.open(file_path('test.jpeg')) }

        it "accepts a single content type string value" do
          allow(uploader).to receive(:content_type_allowlist).and_return('image/png')

          expect { uploader.cache!(png_file) }.not_to raise_error
        end

        it "accepts a single content type regular expression value" do
          allow(uploader).to receive(:content_type_allowlist).and_return(%r{image/(png|gif)})

          expect { uploader.cache!(ruby_file) }.not_to raise_error
        end
      end

      context "with a crafted content type" do
        before do
          allow(bork_file).to receive(:content_type).and_return('text/plain; image/png')
          allow(uploader).to receive(:content_type_allowlist).and_return('image/png')
        end

        it "does not allow spoofing" do
          expect { uploader.cache!(bork_file) }.to raise_error(CarrierWave::IntegrityError)
        end
      end

      context "when the extension names a type of its own" do
        before { allow(uploader).to receive(:content_type_allowlist).and_return([%r{image/(png|gif)}]) }

        it "refuses a file declared as an allowed type and named as one which is not" do
          expect { uploader.cache!(stub_tempfile('bork.txt', 'image/png', 'x.html')) }.to raise_error(CarrierWave::IntegrityError, %r{text/html})
        end

        it "refuses an allowed file named as a type which is not" do
          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/gif', 'x.html')) }.to raise_error(CarrierWave::IntegrityError, %r{text/html})
        end

        it "refuses an extension which names no type, which a web server may still know" do
          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/gif', 'x.shtml')) }.to raise_error(CarrierWave::IntegrityError)
        end

        it "refuses a file with no extension, which a web server may send without a type" do
          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/gif', 'ruby')) }.to raise_error(CarrierWave::IntegrityError, %r{application/octet-stream})
        end

        it "refuses a name made of a dot and an extension, which Ruby takes as no extension" do
          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/gif', '.svg')) }.to raise_error(CarrierWave::IntegrityError, %r{application/octet-stream})
          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/gif', '.htaccess')) }.to raise_error(CarrierWave::IntegrityError, %r{application/octet-stream})
        end

        it "refuses a name ending in a dot, in which Ruby 2.5 and 2.6 find no extension" do
          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/gif', 'x.html.')) }.to raise_error(CarrierWave::IntegrityError, %r{application/octet-stream})
        end

        it "accepts a file with no extension when the list admits application/octet-stream" do
          allow(uploader).to receive(:content_type_allowlist).and_return([%r{image/(png|gif)}, 'application/octet-stream'])
          uploader_class.dangerously_accept_names_served_by_another_extension = true

          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/gif', 'ruby')) }.not_to raise_error
        end

        it "refuses an allowed file named as a type the list leaves out" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['image/png'])

          expect { uploader.cache!(ruby_file) }.to raise_error(CarrierWave::IntegrityError, %r{image/gif})
        end

        it "refuses an extension naming a kind of the allowed type, which may be served as something else entirely" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['text/plain'])
          uploader_class.dangerously_accept_names_served_by_another_extension = true

          expect { uploader.cache!(stub_tempfile('bork.txt', 'text/plain', 'x.svg')) }.to raise_error(CarrierWave::IntegrityError, %r{image/svg\+xml})
        end

        it "goes by the name the file is cached under, whatever name it is stored under" do
          uploader_class.class_eval { def filename; 'avatar.png'; end }

          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/png', 'x.html')) }.to raise_error(CarrierWave::IntegrityError, %r{text/html})
        end

        it "goes by the extension a conversion gives the file" do
          allow(uploader).to receive(:force_extension).and_return('png')

          expect { uploader.cache!(stub_tempfile('ruby.gif', 'image/png', 'x.html')) }.not_to raise_error
        end
      end

      context "when the file is precompressed" do
        def compressed_file(name, content, content_type)
          tempfile = Tempfile.new(name)
          tempfile.binmode
          tempfile.write(content)
          tempfile.rewind
          allow(tempfile).to receive_messages(original_filename: name, content_type: content_type)
          tempfile
        end

        let(:gzip) { Zlib.gzip('<script>alert(1)</script>') }

        it "refuses a file which a web server serves in answer to a request for a type the list leaves out" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['application/gzip'])

          expect { uploader.cache!(compressed_file('x.html.gz', gzip, 'application/gzip')) }.to raise_error(CarrierWave::IntegrityError, %r{text/html})
        end

        it "refuses one compressed with Brotli or Zstandard as well" do
          # Marcel 1.0 does not know .zst, and takes such a file as application/octet-stream
          allow(uploader).to receive(:content_type_allowlist).and_return(['application/x-brotli', 'application/zstd', 'application/octet-stream'])
          uploader_class.dangerously_accept_names_served_by_another_extension = true

          expect { uploader.cache!(compressed_file('x.html.br', 'not sniffed', 'application/x-brotli')) }.to raise_error(CarrierWave::IntegrityError, %r{text/html})
          expect { uploader.cache!(compressed_file('x.html.zst', "\x28\xB5\x2F\xFD".b, 'application/zstd')) }.to raise_error(CarrierWave::IntegrityError, %r{text/html})
        end

        it "accepts one whose name without the suffix names an allowed type" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['application/gzip', 'text/plain'])
          uploader_class.dangerously_accept_names_served_by_another_extension = true

          expect { uploader.cache!(compressed_file('x.txt.gz', gzip, 'application/gzip')) }.not_to raise_error
        end

        it "accepts one whose name has no extension without the suffix" do
          allow(uploader).to receive(:content_type_allowlist).and_return(['application/gzip'])

          expect { uploader.cache!(compressed_file('x.gz', gzip, 'application/gzip')) }.not_to raise_error
        end
      end
    end

    context "when there is a whitelist" do
      it "uses the whitelist but shows deprecation" do
        allow(uploader).to receive(:content_type_whitelist).and_return(['image/gif'])

        expect(CarrierWave.deprecator).to receive(:warn).with('#content_type_whitelist is deprecated, use #content_type_allowlist instead.')
        expect {
          uploader.cache!(bork_file)
        }.to raise_error(CarrierWave::IntegrityError)
      end

      it "looks for content_type_allowlist first for I18n translation" do
        allow(uploader).to receive(:content_type_allowlist).and_return(['image/gif'])

        change_locale_and_store_translations(:nl, :errors => {
          :messages => {
            :content_type_whitelist_error => "this will not be used",
            :content_type_allowlist_error => "Het is niet toegestaan om %{content_type} bestanden te uploaden"
          }
        }) do
          expect {
            uploader.cache!(bork_file)
          }.to raise_error(CarrierWave::IntegrityError, 'Het is niet toegestaan om text/plain bestanden te uploaden')
        end
      end
    end
  end
end
