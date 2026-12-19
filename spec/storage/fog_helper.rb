shared_examples "Fog storage" do |fog_credentials|
  describe "with #{fog_credentials[:provider]} provider", with_retry: !Fog.mocking do
    before do
      WebMock.disable! unless Fog.mocking?
      CarrierWave.configure do |config|
        config.reset_config
        config.fog_attributes = {}
        config.fog_credentials = fog_credentials
        config.fog_directory = CARRIERWAVE_DIRECTORY
        config.fog_public = true
        config.fog_use_ssl_for_aws = true
        config.cache_storage = :fog
      end

      eval <<~RUBY
        class FogSpec#{fog_credentials[:provider]}Uploader < CarrierWave::Uploader::Base
          storage :fog
        end
      RUBY

      @provider = fog_credentials[:provider]

      @uploader_class = eval("FogSpec#{@provider}Uploader")
      @uploader = @uploader_class.new
      allow(@uploader).to receive(:store_path).and_return('uploads/test.jpg')

      @storage = CarrierWave::Storage::Fog.new(@uploader)
      @directory = @storage.connection.directories.get(CARRIERWAVE_DIRECTORY) || @storage.connection.directories.create(:key => CARRIERWAVE_DIRECTORY, :public => true)
    end

    after do
      if Fog.mocking?
        @directory.service.reset_data
      else
        @directory.files.each { |file| file.destroy }
      end
      CarrierWave.configure do |config|
        config.reset_config
      end
      WebMock.enable! unless Fog.mocking?
    end

    shared_examples_for "#{fog_credentials[:provider]} storage accepting files" do
      describe '#store!' do
        let(:store_path) { 'uploads/test.jpg' }

        before do
          allow(@uploader).to receive(:store_path).and_return(store_path)
          @fog_file = @storage.store!(file)
        end

        it "should upload the file" do
          # reading the file after upload should return the body, not a closed tempfile
          expect(@fog_file.read).to eq('this is stuff')
          # make sure it actually uploaded to the service, too
          expect(@directory.files.get(store_path).body).to eq('this is stuff')
        end

        it "should have a path" do
          expect(@fog_file.path).to eq(store_path)
        end

        it "should have a content_type" do
          expect(@fog_file.content_type).to eq(file.content_type)
          expect(@directory.files.get(store_path).content_type).to eq(file.content_type)
        end

        it "should have an extension" do
          expect(@fog_file.extension).to eq("jpg")
        end

        context "without extension" do

          let(:store_path) { 'uploads/test' }

          it "should have no extension" do
            expect(@fog_file.extension).to eq("")
          end

        end

        it "should return filesize" do
          expect(@fog_file.size).to eq(13)
        end

        it "should be deletable" do
          @fog_file.delete
          expect(@directory.files.head(store_path)).to eq(nil)
        end

        it "should be readable" do
          expect(@fog_file.read).to eq "this is stuff"
        end

        context "when the file has been deleted" do
          before { @fog_file.delete }

          it "should not error getting the file size" do
            expect { @fog_file.size }.not_to raise_error
          end

          it "should not error getting the content type" do
            expect { @fog_file.content_type }.not_to raise_error
          end

          it "should not return false for content type" do
            expect(@fog_file.content_type).not_to be false
          end

          it "should let #exists? be false" do
            expect(@fog_file.exists?).to be false
          end
        end
      end
    end

    describe "with a valid Hash" do
      let(:file) do
        CarrierWave::SanitizedFile.new(
          :tempfile => stub_merb_tempfile('test.jpg'),
          :filename => 'test.jpg',
          :content_type => 'image/jpeg'
        )
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe "with a valid Hash which has StringIO as the tempfile" do
      let(:file) do
        CarrierWave::SanitizedFile.new(
          :tempfile => StringIO.new('this is stuff'),
          :filename => 'test.jpg',
          :content_type => 'image/jpeg'
        )
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe "with a valid Tempfile" do
      let(:file) do
        CarrierWave::SanitizedFile.new(stub_tempfile('test.jpg', 'image/jpeg'))
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe "with a valid StringIO" do
      let(:file) do
        CarrierWave::SanitizedFile.new(stub_stringio('test.jpg', 'image/jpeg'))
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe "with a valid File object" do
      let(:file) do
        CarrierWave::SanitizedFile.new(stub_file('test.jpg', 'image/jpeg'))
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe "with a valid File object with an explicit content type" do
      let(:file) do
        CarrierWave::SanitizedFile.new(stub_file('test.jpg', 'image/jpeg')).tap do |f|
          f.content_type = 'image/jpg'
        end
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe "with a valid path" do
      let(:file) do
        CarrierWave::SanitizedFile.new(file_path('test.jpg'))
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe "with a valid Pathname" do
      let(:file) do
        CarrierWave::SanitizedFile.new(Pathname.new(file_path('test.jpg')))
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe "with a CarrierWave::Storage::Fog::File" do
      let(:file) do
        CarrierWave::Storage::Fog::File.new(@uploader, @storage, 'test.jpg').
          tap{|file|
          file.store(CarrierWave::SanitizedFile.new(
                       :tempfile => StringIO.new('this is stuff'), :content_type => 'image/jpeg'
                     ))
        }
      end

      it_should_behave_like "#{fog_credentials[:provider]} storage accepting files"
    end

    describe '#cache!' do
      # A Tempfile, as #cache! takes ownership of the given file
      let(:file) { CarrierWave::SanitizedFile.new(stub_tempfile('test.jpg', 'image/jpeg')) }

      before do
        allow(@uploader).to receive(:cache_path).and_return('uploads/tmp/test.jpg')
      end

      after { FileUtils.rm_rf(public_path) }

      it "should stage the file locally, deferring the upload" do
        cached_file = @storage.cache!(file)

        expect(cached_file).to be_a(CarrierWave::SanitizedFile)
        expect(@directory.files.head('uploads/tmp/test.jpg')).to be_nil
      end

      context "with the cache_only option set to true" do
        before { allow(@uploader).to receive(:cache_only).and_return(true) }

        it "should upload the file right away, as there's nothing to defer" do
          expect(@storage.cache!(file)).to be_a(CarrierWave::Storage::Fog::File)
          expect(@directory.files.get('uploads/tmp/test.jpg').body).to eq('this is stuff')
        end
      end
    end

    describe '#materialize_cache!' do
      let(:file) { CarrierWave::SanitizedFile.new(stub_tempfile('test.jpg', 'image/jpeg')) }
      let(:cached_file) { @storage.cache!(file) }

      before do
        allow(@uploader).to receive(:cache_path).and_return('uploads/tmp/test.jpg')
      end

      after { FileUtils.rm_rf(public_path) }

      it "should upload the staged file" do
        fog_file = @storage.materialize_cache!(cached_file)

        expect(fog_file).to be_a(CarrierWave::Storage::Fog::File)
        expect(@directory.files.get('uploads/tmp/test.jpg').body).to eq('this is stuff')
      end

      it "should preserve content type" do
        expect(@storage.materialize_cache!(cached_file).content_type).to eq('image/jpeg')
      end

      it "goes by what the bytes say for a file a client uploaded itself" do
        @directory.files.create(:key => 'uploads/lying.png', :body => '<html>x</html>',
                                :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)

        file = CarrierWave::Storage::Fog::File.new(@uploader, @storage, 'uploads/lying.png')

        expect(file.content_type).to eq('text/html')
      end

      it "keeps saying so when such a file's bytes identify nothing" do
        @directory.files.create(:key => 'uploads/plain.bin', :body => 'just words',
                                :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)

        file = CarrierWave::Storage::Fog::File.new(@uploader, @storage, 'uploads/plain.bin')

        expect(file.content_type).to eq(CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
      end

      it "takes the service's word for a file CarrierWave put there, without reading it" do
        @directory.files.create(:key => 'uploads/ours.png', :body => '<html>x</html>',
                                :content_type => 'image/png')

        file = CarrierWave::Storage::Fog::File.new(@uploader, @storage, 'uploads/ours.png')

        expect(file.send(:directory).files).not_to receive(:get)
        expect(file.content_type).to eq('image/png')
      end

      context "for a file a client uploaded itself, when it is taken up" do
        let(:png) { "\x89PNG\r\n\x1a\n".b + ("\0" * 100_000) }

        before do
          @directory.files.create(:key => 'uploads/tmp/direct.png', :body => png,
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE,
                                  :content_disposition => 'attachment')
          @cached = CarrierWave::Storage::Fog::File.new(@uploader, @storage, 'uploads/tmp/direct.png')
        end

        it "asks the copy to replace the type and disposition it was uploaded with" do
          options = @cached.send(:copy_options)

          case @provider
          when 'AWS'
            expect(options).to include('Content-Type' => 'image/png', 'x-amz-metadata-directive' => 'REPLACE')
          when 'Google'
            if @cached.send(:google_json?)
              expect(options).to include(content_type: 'image/png')
            else
              expect(options).to include('Content-Type' => 'image/png', 'x-goog-metadata-directive' => 'REPLACE')
            end
          end
        end

        it "takes the type its name says when that is a kind of what its bytes say, as a file uploaded through the application does" do
          @directory.files.create(:key => 'uploads/tmp/direct.svg',
                                  :body => '<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg"></svg>',
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
          svg = CarrierWave::Storage::Fog::File.new(@uploader, @storage, 'uploads/tmp/direct.svg')

          expect(svg.content_type).to eq('image/svg+xml')
        end

        it "is left in the cache once stored, as its url would create it again" do
          @directory.files.create(:key => 'uploads/tmp/1369894322-345-1234-2256/direct.png', :body => png,
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)

          uploader = @uploader_class.new
          uploader.retrieve_from_cache!('1369894322-345-1234-2256/direct.png')
          uploader.store!

          expect(@directory.files.get('uploads/direct.png').body).to eq(png)
          expect(@directory.files.head('uploads/tmp/1369894322-345-1234-2256/direct.png')).not_to be_nil
        end

        it "is left in the cache once removed, as its url would create it again" do
          @directory.files.create(:key => 'uploads/tmp/1369894322-345-1234-2257/direct.png', :body => png,
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)

          uploader = @uploader_class.new
          uploader.retrieve_from_cache!('1369894322-345-1234-2257/direct.png')
          uploader.remove!

          expect(@directory.files.head('uploads/tmp/1369894322-345-1234-2257/direct.png')).not_to be_nil
        end

        it "is refused by an uploader which checks the dimensions, as that needs the whole image" do
          @directory.files.create(:key => 'uploads/tmp/1369894322-345-1234-2259/direct.jpg', :body => File.binread(file_path('landscape.jpg')),
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
          uploader = Class.new(@uploader_class) { include CarrierWave::MiniMagick }.new
          allow(uploader).to receive(:height_range).and_return(1..4000)

          expect { uploader.retrieve_from_cache!('1369894322-345-1234-2259/direct.jpg') }
            .to raise_error(CarrierWave::IntegrityError)
          expect(uploader).to be_blank
        end

        it "refuses to store other bytes put at its key after it was checked" do
          key = 'uploads/tmp/1369894322-345-1234-2258/direct.png'
          @directory.files.create(:key => key, :body => png,
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
          uploader = @uploader_class.new
          allow(uploader).to receive(:content_type_allowlist).and_return(%w[image/png])
          uploader.retrieve_from_cache!('1369894322-345-1234-2258/direct.png')

          # the key freed and created again through the url, before the copy
          @directory.files.create(:key => key, :body => '<html><script>alert(1)</script></html>',
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)

          expect { uploader.store! }.to raise_error(CarrierWave::IntegrityError)
          expect(@directory.files.head('uploads/direct.png')).to be_nil
        end

        context "in a mount" do
          let(:cache_name) { '1369894322-345-1234-2260/direct.png' }
          let(:model) do
            model_class = Class.new { extend CarrierWave::Mount }
            model_class.mount_uploader(:image, @uploader_class)
            model_class.new
          end

          before do
            @directory.files.create(:key => "uploads/tmp/#{cache_name}", :body => png,
                                    :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
          end

          it "leaves it in the cache when the same form asks for the file to be removed" do
            model.image_cache = cache_name
            model.remove_image!
            model.remove_previously_stored_image

            expect(@directory.files.head("uploads/tmp/#{cache_name}")).not_to be_nil
          end

          it "leaves it in the cache when the same form gives another file" do
            model.image_cache = cache_name
            model.image = File.open(file_path('test.jpg'))
            model.store_image!
            model.remove_previously_stored_image

            expect(@directory.files.head("uploads/tmp/#{cache_name}")).not_to be_nil
          end

          it "is refused as a file is by a field which checks the dimensions" do
            jpeg_cache_name = '1369894322-345-1234-2261/direct.jpg'
            @directory.files.create(:key => "uploads/tmp/#{jpeg_cache_name}", :body => File.binread(file_path('landscape.jpg')),
                                    :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
            uploader_class = Class.new(@uploader_class) do
              include CarrierWave::MiniMagick
              def height_range
                1..4000
              end
            end
            model_class = Class.new { extend CarrierWave::Mount }
            model_class.mount_uploader(:image, uploader_class)
            model = model_class.new

            expect { model.image_cache = jpeg_cache_name }.not_to raise_error
            expect(model.image).to be_blank
            expect(model.image_integrity_errors).to contain_exactly(an_instance_of(CarrierWave::IntegrityError))
          end
        end

        it "stores it when the bytes are the ones checked" do
          @directory.files.create(:key => 'uploads/tmp/1369894322-345-1234-2259/direct.png', :body => png,
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
          uploader = @uploader_class.new
          allow(uploader).to receive(:content_type_allowlist).and_return(%w[image/png])
          uploader.retrieve_from_cache!('1369894322-345-1234-2259/direct.png')

          expect { uploader.store! }.not_to raise_error
          expect(@directory.files.get('uploads/direct.png').body).to eq(png)
        end

        it "checks an empty one as any other" do
          @directory.files.create(:key => 'uploads/tmp/1369894322-345-1234-2255/zero.png', :body => '',
                                  :content_type => CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
          allow(@uploader).to receive(:content_type_allowlist).and_return(%w[image/png])
          allow(@uploader).to receive(:cache_path).and_call_original

          expect {
            @uploader.retrieve_from_cache!('1369894322-345-1234-2255/zero.png')
          }.to raise_error(CarrierWave::IntegrityError)
        end

        # The services' doubles neither serve a range nor replace metadata the way the
        # services do, so these are for the services themselves
        unless Fog.mocking?
          it "reads no more of it than identifying the type takes" do
            received = 0
            # Once: a file which fetched its body again would come back here for it
            expect(@cached.send(:directory).files).to receive(:get).once.and_wrap_original do |original, key, options, &block|
              original.call(key, options) do |chunk, *rest|
                received += chunk.bytesize
                block.call(chunk, *rest)
              end
            end

            expect(@cached.content_type).to eq('image/png')
            expect(received).to eq(64 * 1024)
          end

          it "stores it under the type its bytes say, and no longer as an attachment" do
            stored = CarrierWave::Storage::Fog::File.new(@uploader, @storage, 'uploads/direct.png')
            stored.store(@cached)

            fetched = @directory.files.get('uploads/direct.png')
            expect(fetched.content_type).to eq('image/png')
            expect(fetched.content_disposition).to be_nil
          end
        end
      end

      it "should remove the locally staged file" do
        staged_path = cached_file.path
        @storage.materialize_cache!(cached_file)

        expect(File.exist?(staged_path)).to be false
      end

      it "should do nothing for a file which is already uploaded" do
        fog_file = @storage.materialize_cache!(cached_file)

        expect(@storage.materialize_cache!(fog_file)).to equal fog_file
      end
    end

    describe 'caching and then storing a file' do
      after { FileUtils.rm_rf(public_path) }

      it "should upload it only once, as the cache is never uploaded to" do
        uploader = @uploader_class.new
        uploader.cache!(CarrierWave::SanitizedFile.new(stub_tempfile('test.jpg', 'image/jpeg')))
        uploader.store!

        expect(@directory.files.all.map(&:key)).to eq ['uploads/test.jpg']
      end
    end

    describe '#cache_stored_file!' do
      before do
        allow(@uploader).to receive(:store_path).and_return('uploads/test.jpg')
        @fog_file = @storage.store!(CarrierWave::SanitizedFile.new(stub_file('test.jpg', 'image/jpeg')))
      end

      it "should cache_stored_file! after store!" do
        uploader = @uploader_class.new
        uploader.store!(@fog_file)
        expect { uploader.cache_stored_file! }.not_to raise_error
      end

      it "should create local file for processing" do
        # a subclass of its own, so that the processor doesn't leak to other examples
        uploader = Class.new(@uploader_class) do
          def check_file
            raise unless File.exist?(file.path)
          end
          process :check_file
        end.new
        uploader.store!(@fog_file)
        uploader.cache_stored_file!
      end
    end

    describe '#retrieve!' do
      # Include timestamp to work around GCS cache behavior
      let(:filename) { "test#{Time.now.to_i}.jpg" }
      before do
        @directory.files.create(:key => "uploads/#{filename}", :body => +'A test, 1234', :public => true)
        allow(@uploader).to receive(:store_path).with(filename).and_return("uploads/#{filename}")
        @fog_file = @storage.retrieve!(filename)
      end

      it "should retrieve the file contents" do
        expect(@fog_file.read.chomp).to eq("A test, 1234")
      end

      it "should have a path" do
        expect(@fog_file.path).to eq("uploads/#{filename}")
      end

      it "should have a public url" do
        unless fog_credentials[:provider] == 'Local'
          expect(@fog_file.public_url).not_to be_nil
        end
      end

      it "should return filesize" do
        expect(@fog_file.size).to eq(12)
      end

      it "should return 0 as the filesize when the size is unknown" do
        allow(@fog_file).to receive(:file).and_return(double(content_length: nil))

        expect(@fog_file.size).to eq(0)
      end

      context "when the file is not there" do
        let(:fog_file) { @storage.retrieve!('nonexistent.jpg') }

        before do
          allow(@uploader).to receive(:store_path).with('nonexistent.jpg').
            and_return('uploads/nonexistent.jpg')
        end

        it "should look it up only once, instead of on every access" do
          expect(fog_file.send(:directory).files).to receive(:head).once.and_call_original

          2.times { expect(fog_file.exists?).to be false }
        end
      end

      it "should be deletable" do
        @fog_file.delete
        expect(@directory.files.head("uploads/#{filename}")).to eq(nil)
      end
    end

    describe '#retrieve_from_cache!' do
      # Include timestamp to work around GCS cache behavior
      let(:filename) { "test#{Time.now.to_i}.jpg" }
      before do
        @directory.files.create(:key => "uploads/tmp/#{filename}", :body => +'A test, 1234', :public => true)
        allow(@uploader).to receive(:cache_path).with(filename).and_return("uploads/tmp/#{filename}")
        @fog_file = @storage.retrieve_from_cache!(filename)
      end

      it "should retrieve the file contents" do
        expect(@fog_file.read.chomp).to eq("A test, 1234")
      end
    end

    describe '#delete_dir' do
      it "should not raise an error when there's nothing to delete" do
        expect { @storage.delete_dir!('foobar') }.not_to raise_error
      end

      it "should delete the local dir a file may have been staged in" do
        dir = public_path('uploads/tmp/deleteme')
        FileUtils.mkdir_p(dir)

        expect { @storage.delete_dir!('uploads/tmp/deleteme') }.
          to change { File.exist?(dir) }.from(true).to(false)
      end
    end

    describe '#direct_upload' do
      before do
        @uploader_class.cache_storage = :fog
        @uploader = @uploader_class.new
      end

      it "gives a url to upload to, and the name to hand the file back under" do
        upload = @uploader.direct_upload(filename: 'test.jpg')

        expect(upload.method).to eq('PUT')
        expect(upload.url).to include(CARRIERWAVE_DIRECTORY)
        expect(URI.parse(upload.url).path).to end_with("/uploads/tmp/#{upload.cache_name}")
      end

      it "has the file land saying that nothing has read it" do
        upload = @uploader.direct_upload(filename: 'test.jpg')

        expect(upload.headers['Content-Type']).to eq(CarrierWave::Uploader::DirectUpload::CONTENT_TYPE)
        expect(upload.headers['Content-Disposition']).to eq('attachment')
      end

      it "makes the url good for creating the file only" do
        upload = @uploader.direct_upload(filename: 'test.jpg')

        create_only = @provider == 'AWS' ? { 'If-None-Match' => '*' } : { 'x-goog-if-generation-match' => '0' }
        expect(upload.headers).to include(create_only)
      end

      unless Fog.mocking?
        it "keeps the url from putting other bytes in place of the file once it is there" do
          upload = @uploader.direct_upload(filename: 'test.jpg')
          put = ->(body) { Excon.put(upload.url, body: body, headers: upload.headers, omit_default_port: true).status }

          expect(put.call('first')).to eq(200)
          expect(put.call('second')).to eq(412)
          expect(@directory.files.get("uploads/tmp/#{upload.cache_name}").body).to eq('first')
        end
      end

      it "takes the file uploaded to that url as a cached one" do
        upload = @uploader.direct_upload(filename: 'test.jpg')
        key = URI.parse(upload.url).path.delete_prefix('/').sub("#{CARRIERWAVE_DIRECTORY}/", '')
        @directory.files.create(:key => key, :body => 'A test, 1234')

        @uploader.retrieve_from_cache!(upload.cache_name)

        expect(@uploader.read).to eq('A test, 1234')
      end
    end

    describe '#direct_upload' do
      it "signs the headers the client is given, as the client has to send them all" do
        signed = nil
        allow(@storage.connection).to receive(:put_object_url) do |_directory, _path, _expires, headers|
          signed = headers.dup
          headers['Date'] = 'now' # fog writes into the hash it signs
          'https://example.com/signed'
        end

        upload = @storage.direct_upload('uploads/tmp/test.jpg', cache_name: 'test.jpg')

        expect(upload.headers).to eq(signed)
        expect(upload.url).to eq('https://example.com/signed')
        expect(upload.cache_name).to eq('test.jpg')
      end

      it "lets the upload stay possible for direct_upload_expiration" do
        allow(@uploader).to receive(:direct_upload_expiration).and_return(60)
        expect(@storage.connection).to receive(:put_object_url)
          .with(anything, anything, be_within(5).of(Time.now + 60), anything).and_return('https://example.com/signed')

        @storage.direct_upload('uploads/tmp/test.jpg', cache_name: 'test.jpg')
      end

      it "refuses a service whose url could replace the file" do
        allow(@uploader).to receive(:fog_credentials).and_return(fog_credentials.merge(provider: 'Rackspace'))

        expect {
          @storage.direct_upload('uploads/tmp/test.jpg', cache_name: 'test.jpg')
        }.to raise_error(NotImplementedError, /Signature Version 4 or Google/)
      end

      if fog_credentials[:provider] == 'AWS'
        it "refuses Signature Version 2, which does not sign the condition" do
          allow(@storage).to receive(:connection).and_return(::Fog::Storage.new(fog_credentials.merge(aws_signature_version: 2)))

          expect {
            @storage.direct_upload('uploads/tmp/test.jpg', cache_name: 'test.jpg')
          }.to raise_error(NotImplementedError, /Signature Version 4 or Google/)
        end

        it "refuses Signature Version 2 when fog takes it from Fog.credentials" do
          allow(Fog).to receive(:credentials).and_return(aws_signature_version: 2)
          allow(@storage).to receive(:connection).and_return(::Fog::Storage.new(fog_credentials))

          expect {
            @storage.direct_upload('uploads/tmp/test.jpg', cache_name: 'test.jpg')
          }.to raise_error(NotImplementedError, /Signature Version 4 or Google/)
        end
      end
    end

    describe '#clean_cache!' do
      let(:today) { Time.now.round }
      let(:five_days_ago) { today.ago(5.days) }
      let(:three_days_ago) { today.ago(3.days) }
      let(:yesterday) { today.yesterday }
      before do
        # Most of these clean everything up to now, which a direct upload's url would otherwise keep
        allow_any_instance_of(@uploader_class).to receive(:direct_upload_expiration).and_return(0)
        # We can't use simple time freezing because of AWS request time check
        [five_days_ago, three_days_ago, yesterday, (today - 1.minute)].each do |created_date|
          key = nil
          Timecop.freeze created_date do
            key = "uploads/tmp/#{CarrierWave.generate_cache_id}/test.jpg"
          end
          @directory.files.create(:key => key, :body => +'A test, 1234', :public => true)
        end
      end

      it "should clear all files older than now in the default cache directory" do
        Timecop.freeze(today) do
          @uploader_class.clean_cached_files!(0)
        end
        expect(@directory.files.all(:prefix => 'uploads/tmp').size).to eq(0)
      end

      it "leaves a file for as long as a direct upload's url could create it again" do
        allow_any_instance_of(@uploader_class).to receive(:direct_upload_expiration).and_return(2.days)
        Timecop.freeze(today) do
          @uploader_class.clean_cached_files!(0)
        end
        expect(@directory.files.all(:prefix => 'uploads/tmp').size).to eq(2)
      end

      it "should clear all files older than, by default, 24 hours in the default cache directory" do
        Timecop.freeze(today) do
          @uploader_class.clean_cached_files!
        end
        expect(@directory.files.all(:prefix => 'uploads/tmp').size).to eq(2)
      end

      it "should permit to set since how many seconds delete the cached files" do
        Timecop.freeze(today) do
          @uploader_class.clean_cached_files!(4.days)
        end
        expect(@directory.files.all(:prefix => 'uploads/tmp').size).to eq(3)
      end

      it "should be aliased on the CarrierWave module" do
        Timecop.freeze(today) do
          CarrierWave.clean_cached_files!
        end
        expect(@directory.files.all(:prefix => 'uploads/tmp').size).to eq(2)
      end

      it "cleans a directory named using old format of cache id" do
        @directory.files.create(:key => "uploads/tmp/#{yesterday.utc.to_i}-100-1234/test.jpg", :body => +'A test, 1234', :public => true)
        Timecop.freeze(today) do
          @uploader_class.clean_cached_files!(0)
        end
        expect(@directory.files.all(:prefix => 'uploads/tmp').size).to eq(0)
      end

      context "when a file which does not conform to the cache_id format exists" do
        before do
          @directory.files.create(:key => "uploads/tmp/invalid", :body => +'A test, 1234', :public => true)
        end

        it "should just ignore that" do
          Timecop.freeze(today) do
            @uploader_class.clean_cached_files!(0)
          end
          expect(@directory.files.all(:prefix => 'uploads/tmp').size).to eq(1)
        end
      end

      context "when a file looking like a cache is outside the cache directory" do
        before do
          %w(uploads/tmp-archive uploads).each do |dir|
            @directory.files.create(:key => "#{dir}/#{five_days_ago.utc.to_i}-100-1234/test.jpg", :body => 'A test, 1234', :public => true)
          end
        end

        it "leaves it alone" do
          Timecop.freeze(today) do
            @uploader_class.clean_cached_files!(0)
          end
          expect(@directory.files.all(:prefix => 'uploads/').map(&:key)).to match_array [
            "uploads/tmp-archive/#{five_days_ago.utc.to_i}-100-1234/test.jpg",
            "uploads/#{five_days_ago.utc.to_i}-100-1234/test.jpg"
          ]
        end

        it "leaves it alone even if the listing ignores the prefix" do
          allow_any_instance_of(@directory.files.class).to receive(:all).and_wrap_original { |original, *| original.call }
          Timecop.freeze(today) do
            @uploader_class.clean_cached_files!(0)
          end
          expect(@directory.files.all(:prefix => 'uploads/').map(&:key)).to match_array [
            "uploads/tmp-archive/#{five_days_ago.utc.to_i}-100-1234/test.jpg",
            "uploads/#{five_days_ago.utc.to_i}-100-1234/test.jpg"
          ]
        end
      end
    end

    describe "CarrierWave::Storage::Fog::File" do
      let(:store_path) { 'uploads/test.jpg' }
      let(:fog_public) { true }
      let(:endpoint) { nil }
      before do
        allow(@uploader).to receive(:store_path).and_return(store_path)
        allow(@uploader).to receive(:fog_public).and_return(fog_public)
        allow(@uploader).to receive(:endpoint).and_return(endpoint)
        @fog_file = @storage.store!(CarrierWave::SanitizedFile.new(stub_file('test.jpg', 'image/jpeg')))
      end

      describe "#authenticated_url" do
        if ['AWS', 'Rackspace', 'Google', 'OpenStack', 'AzureRM', 'Aliyun', 'backblaze'].include?(@provider)
          it "should have an authenticated_url" do
            expect(@fog_file.authenticated_url).not_to be_nil
          end
        end

        if ['AWS', 'Rackspace', 'Google', 'OpenStack', 'AzureRM'].include?(@provider)
          it "should have an custom authenticated_url" do
            timestamp = ::Fog::Time.now + 999
            case @provider
            when "AWS"
              expect(@fog_file.authenticated_url({expire_at: timestamp })).to include("Expires=999&")
            when "Google"
              expect(@fog_file.authenticated_url({expire_at: timestamp })).to include("Expires=#{timestamp.to_i}")
            end
          end
        end

        if @provider == 'AWS'
          context 'in a timezone with DST' do
            before do
              @prev_tz = ENV['TZ']
              ENV['TZ'] = 'US/Pacific'
            end
            after { ENV['TZ'] = @prev_tz }

            it "should generate a proper X-Amz-Expires when expires spans a move to DST" do
              Timecop.freeze(Time.at(1477932000)) do |now|
                expiration = 7 * 24 * 60 * 60 # 1 week
                allow(@uploader).to receive(:fog_authenticated_url_expiration).and_return(expiration)
                expect(@fog_file.authenticated_url).to include("X-Amz-Expires=#{expiration}")
              end
            end

            it "should generate a proper X-Amz-Expires when expires spans a move to DST and an ActiveRecord::Duration is provided" do
              Timecop.freeze(Time.at(1477932000)) do |now|
                expiration = 1.week
                allow(@uploader).to receive(:fog_authenticated_url_expiration).and_return(expiration)
                expect(@fog_file.authenticated_url).to include("X-Amz-Expires=#{expiration}")
              end
            end
          end
        end

        if ['AWS', 'Google'].include?(@provider)
          it "should handle query params" do
            url = @fog_file.url(:query => {"response-content-disposition" => "attachment"})
            expect(url).to match(/response-content-disposition=attachment/)
            unless Fog.mocking?
              # Workaround for S3 SignatureDoesNotMatch issue
              #   https://github.com/excon/excon/issues/475
              Excon.defaults[:omit_default_port] = true
              response = Excon.get(url)
              expect(response.status).to be 200
              expect(response.headers["Content-Disposition"]).to eq("attachment")
            end
          end

          it "should not use #file to get signed url" do
            allow(@fog_file).to receive(:file).and_return(nil)
            expect { @fog_file.url }.not_to raise_error
          end
        end
      end

      describe "#read" do
        it "returns the content" do
          expect(@fog_file.read).to eq 'this is stuff'
        end

        context "when the local file doesn't exist" do
          let(:original_path) { @fog_file.send(:file).body.path }
          let(:temporary_path) { File.join(File.dirname(original_path), 'test.bak') }
          before { File.rename original_path, temporary_path }
          after { File.rename temporary_path, original_path }

          it "returns the remote content" do
            expect(@fog_file.read).to eq 'this is stuff'
          end
        end

        context "when the remote file doesn't exist" do
          before do
            @fog_file.delete
          end

          it "returns nil" do
            expect(@fog_file.read).to be nil
          end
        end
      end

      describe "#public_url" do
        unless fog_credentials[:provider] == 'Local'
          it "should exist" do
            expect(@fog_file.public_url).not_to be_nil
          end

          context "when the url contains plus sign" do
            let(:store_path) { 'uploads/test+.jpg' }

            it "should be URL encoded" do
              expect(@fog_file.public_url).to include('test%2B.jpg')
            end
          end

          unless Fog.mocking?
            context "when fog_public is true" do
              # Include timestamp to work around GCS cache behavior
              let(:store_path) { "uploads/test#{Time.now.to_i}.jpg" }

              it "is accessible" do
                expect(URI.open(@fog_file.public_url).read).to eq('this is stuff')
              end
            end

            context "when fog_public is false" do
              # Include timestamp to work around GCS cache behavior
              let(:store_path) { "uploads/test#{Time.now.to_i}.jpg" }
              let(:fog_public) { false }

              it "is not accessible" do
                expect { URI.open(@fog_file.public_url) }.to raise_error OpenURI::HTTPError
              end
            end
          end
        end

        case fog_credentials[:provider]
        when 'AWS'
          it "should use accelerate domain if fog_aws_accelerate is true" do
            allow(@uploader).to receive(:fog_aws_accelerate).and_return(true)
            expect(@fog_file.public_url).to include("https://#{CARRIERWAVE_DIRECTORY}.s3-accelerate.amazonaws.com")
          end

          it 'raises an error when both :endpoint and :fog_aws_fips=true' do
            allow(@uploader).to receive(:fog_credentials).and_return(@uploader.fog_credentials.merge(endpoint: 'https://custom-endpoint.example.com'))
            allow(@uploader).to receive(:fog_directory).and_return('SiteAssets')
            allow(@uploader).to receive(:fog_aws_fips).and_return(true)
            expect { @fog_file.url }.to raise_error RuntimeError, /incompatible/
          end

          it 'returns endpoint+bucket when :endpoint and !:fog_aws_fips' do
            allow(@uploader).to receive(:fog_credentials).and_return(@uploader.fog_credentials.merge(endpoint: 'https://custom-endpoint.example.com'))
            allow(@uploader).to receive(:fog_directory).and_return('SiteAssets')
            allow(@uploader).to receive(:fog_aws_fips).and_return(false)
            expect(@fog_file.url).to include('https://custom-endpoint.example.com/SiteAssets')
          end

          context 'when the directory is not a valid subdomain' do
            it "should not use a subdomain URL for AWS" do
              allow(@uploader).to receive(:fog_directory).and_return('SiteAssets')
              expect(@fog_file.public_url).to include('https://s3.amazonaws.com/SiteAssets')
            end

            it "should not use a subdomain URL for AWS if https" do
              allow(@uploader).to receive(:fog_use_ssl_for_aws).and_return(true)
              allow(@uploader).to receive(:fog_directory).and_return('foo.bar')
              expect(@fog_file.public_url).to include('https://s3.amazonaws.com/foo.bar')
            end

            it "should use a subdomain URL for AWS if http && the directory is not accessible over https as a virtual hosted bucket" do
              allow(@uploader).to receive(:fog_use_ssl_for_aws).and_return(false)
              allow(@uploader).to receive(:fog_directory).and_return('foo.bar')
              expect(@fog_file.public_url).to include('http://foo.bar.s3.amazonaws.com/')
            end

            {
              nil            => 's3.amazonaws.com',
              'us-east-1'    => 's3.amazonaws.com',
              'us-east-2'    => 's3.us-east-2.amazonaws.com',
              'eu-central-1' => 's3.eu-central-1.amazonaws.com',
              'us-gov-west-1' => 's3.us-gov-west-1.amazonaws.com'
            }.each do |region, expected_host|
              it "should use a #{expected_host} hostname when using path style for access #{region} region" do
                allow(@uploader).to receive(:fog_use_ssl_for_aws).and_return(true)
                allow(@uploader).to receive(:fog_directory).and_return('foo.bar')

                allow(@uploader).to receive(:fog_credentials).and_return(@uploader.fog_credentials.merge(region: region))

                expect(@fog_file.public_url).to include("https://#{expected_host}/foo.bar")
              end
            end
          end

          context 'when the directory is not a valid subdomain and :fog_aws_fips' do
            [
              'us-east-1',
              'us-east-2',
              'us-gov-west-1'
            ].each do |region|
              it "raises an error" do
                allow(@uploader).to receive(:fog_use_ssl_for_aws).and_return(true)
                allow(@uploader).to receive(:fog_directory).and_return('foo.bar')
                allow(@uploader).to receive(:fog_aws_fips).and_return(true)
                allow(@uploader).to receive(:fog_credentials).and_return(@uploader.fog_credentials.merge(region: region))

                expect { @fog_file.url }.to raise_error RuntimeError, /Virtual Hosted-Style/
              end
            end
          end

          context 'when the directory is a valid subdomain' do
            {
              nil            => 'foobar.s3.amazonaws.com',
              'us-east-1'    => 'foobar.s3.amazonaws.com',
              'us-east-2'    => 'foobar.s3.us-east-2.amazonaws.com',
              'eu-central-1' => 'foobar.s3.eu-central-1.amazonaws.com'
            }.each do |region, expected_host|
              it "should use a #{expected_host} hostname when using path style for access #{region} region" do
                allow(@uploader).to receive(:fog_use_ssl_for_aws).and_return(true)
                allow(@uploader).to receive(:fog_directory).and_return('foobar')

                allow(@uploader).to receive(:fog_credentials).and_return(@uploader.fog_credentials.merge(region: region))

                expect(@fog_file.public_url).to include("https://#{expected_host}/")
              end
            end
          end

          context 'when the directory is a valid subdomain and :fog_aws_fips' do
            {
              'us-east-1'    => 'foobar.s3-fips.us-east-1.amazonaws.com',
              'us-east-2'    => 'foobar.s3-fips.us-east-2.amazonaws.com',
              'eu-central-1' => 'foobar.s3-fips.eu-central-1.amazonaws.com', # Carrierwave shouldn't know which regions are FIPS-capable
              'us-gov-west-1' => 'foobar.s3-fips.us-gov-west-1.amazonaws.com'
            }.each do |region, expected_host|
              it "should use a #{expected_host} hostname when using path style for access #{region} region" do
                allow(@uploader).to receive(:fog_use_ssl_for_aws).and_return(true)
                allow(@uploader).to receive(:fog_directory).and_return('foobar')
                allow(@uploader).to receive(:fog_aws_fips).and_return(true)
                allow(@uploader).to receive(:fog_credentials).and_return(@uploader.fog_credentials.merge(region: region))

                expect(@fog_file.public_url).to include("https://#{expected_host}/")
              end
            end
          end

          it "should use https as a default protocol" do
            expect(@uploader.fog_use_ssl_for_aws).to be true
            expect(@fog_file.public_url).to start_with 'https://'
          end

          it "should use http when fog_use_ssl_for_aws is set to false" do
            allow(@uploader).to receive(:fog_use_ssl_for_aws).and_return(false)
            expect(@fog_file.public_url).to start_with 'http://'
          end
        when 'Google'
          it "should use the google public url if available" do
            allow(@uploader).to receive(:fog_directory).and_return('SiteAssets')
            expect(@fog_file.public_url).to include('https://storage.googleapis.com/SiteAssets')
          end
        end

        context "with asset_host" do
          before { allow(@uploader).to receive(:asset_host).and_return(asset_host) }
          let(:asset_host) { "http://foo.bar" }

          it "should have a asset_host rooted public_url" do
            expect(@fog_file.public_url).to eq('http://foo.bar/uploads/test.jpg')
          end

          it "should have a asset_host rooted url" do
            expect(@fog_file.url).to eq('http://foo.bar/uploads/test.jpg')
          end

          it "should always have the same asset_host rooted url" do
            expect(@fog_file.url).to eq('http://foo.bar/uploads/test.jpg')
            expect(@fog_file.url).to eq('http://foo.bar/uploads/test.jpg')
          end

          context "given as a proc" do
            let(:asset_host) { proc { |storage| expect(storage).to be_instance_of ::CarrierWave::Storage::Fog::File } }

            it "should be the uploader" do
              @fog_file.public_url
            end
          end
        end
      end

      describe "#url" do
        unless fog_credentials[:provider] == 'Local'
          it "should exist" do
            expect(@fog_file.url).not_to be_nil
          end

          context "when fog_public is true" do
            before { allow(@uploader).to receive(:fog_public).and_return(true) }

            it "uses #public_url" do
              expect(@fog_file.url).to eq @fog_file.public_url
            end
          end

          context "when fog_public is false" do
            before { allow(@uploader).to receive(:fog_public).and_return(false) }

            it "uses #authenticated_url" do
              expect(@fog_file.url).to eq @fog_file.authenticated_url
            end
          end
        end
      end

      describe "#filename" do
        it 'can be retrieved' do
          expect(@fog_file.filename).to eq('test.jpg')
        end

        context "when fog_public is false" do
          before { allow(@uploader).to receive(:fog_public).and_return(false) }

          it "does not include credentials" do
            expect(@fog_file.filename).to eq('test.jpg')
          end
        end
      end

      describe '#store' do
        context 'when the given file is already at the destination' do
          it "keeps the stored file instead of copying it onto itself" do
            destination = CarrierWave::Storage::Fog::File.new(@uploader, @storage, @fog_file.path)
            expect(@fog_file.send(:file)).not_to receive(:copy)

            expect(destination.store(@fog_file)).to be true
            expect(@directory.files.get(@fog_file.path).body).to eq('this is stuff')
          end
        end
      end

      describe '#copy_to' do
        it "uses Fog's File#copy, instead of Storage#copy_object" do
          expect(@fog_file.send(:file)).to receive(:copy).with(anything, 'uploads/new_path.jpg', anything).and_call_original

          @fog_file.copy_to('uploads/new_path.jpg')
        end

        context 'when the destination is where the file already is' do
          it "leaves the file alone instead of copying it onto itself" do
            expect(@fog_file.send(:file)).not_to receive(:copy)

            @fog_file.copy_to(@fog_file.path)
          end

          it "returns a file at that path" do
            copy = @fog_file.copy_to(@fog_file.path)

            expect(copy.path).to eq(@fog_file.path)
            expect(copy.read).to eq('this is stuff')
          end
        end
      end

      describe '#to_file' do
        subject(:localfile) { @fog_file.to_file }

        it "returns a local file" do
          is_expected.to be_a(File)
        end

        it "returns a readable" do
          expect(subject.read).to eq 'this is stuff'
        end
      end

      # What a copy is told so that it takes the metadata it is given
      def replace_metadata
        case @provider
        when 'AWS' then { 'x-amz-metadata-directive' => 'REPLACE' }
        when 'Google' then @fog_file.send(:google_json?) ? {} : { 'x-goog-metadata-directive' => 'REPLACE' }
        else {}
        end
      end

      def google_content_type
        @fog_file.send(:google_json?) ? { content_type: @fog_file.content_type } : { 'Content-Type' => @fog_file.content_type }
      end

      describe '#copy_options' do
        let(:fog_attributes) { { 'x-amz-server-side-encryption' => 'AES256' } }

        before do
          if @provider == 'AWS'
            allow(@uploader).to receive(:fog_attributes).and_return(fog_attributes)
          end
        end

        it 'includes custom attributes' do
          case @provider
          when 'AWS'
            expect(@storage.connection).to receive(:copy_object)
              .with(anything, anything, anything, anything,
                    { "Content-Type"=>@fog_file.content_type, "x-amz-acl"=>"public-read", **replace_metadata, 'x-amz-server-side-encryption' => 'AES256' }).and_call_original
          when 'Google'
            expect(@storage.connection).to receive(:copy_object)
              .with(anything, anything, anything, anything,
                    { destination_predefined_acl: "publicRead", **google_content_type, **replace_metadata }).and_call_original
          else
            expect(@storage.connection).to receive(:copy_object)
              .with(anything, anything, anything, anything, { "Content-Type"=>@fog_file.content_type }).and_call_original
          end

          @fog_file.copy_to('uploads/new_path.jpg')
        end
      end

      describe '#acl_header' do
        it 'includes the acl when necessary' do
          case @provider
          when 'AWS'
            expect(@storage.connection).to receive(:copy_object)
              .with(anything, anything, anything, anything, { "Content-Type"=>@fog_file.content_type, "x-amz-acl"=>"public-read", **replace_metadata }).and_call_original
          when 'Google'
            expect(@storage.connection).to receive(:copy_object)
              .with(anything, anything, anything, anything,
                    { destination_predefined_acl: "publicRead", **google_content_type, **replace_metadata }).and_call_original
          else
            expect(@storage.connection).to receive(:copy_object)
              .with(anything, anything, anything, anything, { "Content-Type"=>@fog_file.content_type }).and_call_original
          end

          @fog_file.copy_to('uploads/new_path.jpg')
        end

        context 'when fog_acl is false' do
          before { allow(@uploader).to receive(:fog_acl).and_return(false) }

          it 'returns an empty hash regardless of provider' do
            expect(@fog_file.send(:acl_header)).to eq({})
          end
        end

        context 'when fog_acl is a custom string' do
          before { allow(@uploader).to receive(:fog_acl).and_return('custom-acl-value') }

          it 'uses the custom value for AWS and Google, empty hash for other providers' do
            case @provider
            when 'AWS'
              expect(@fog_file.send(:acl_header)).to eq({ 'x-amz-acl' => 'custom-acl-value' })
            when 'Google'
              expect(@fog_file.send(:acl_header)).to eq({ destination_predefined_acl: 'custom-acl-value' })
            else
              expect(@fog_file.send(:acl_header)).to eq({})
            end
          end
        end
      end

      describe '#empty?' do
        it "returns false when the file exists" do
          expect(@fog_file.empty?).to be false
        end

        context "when the remote file doesn't exist" do
          before do
            @fog_file.delete
          end

          it "returns true" do
            expect(@fog_file.empty?).to be true
          end
        end

        context "when the remote file has no content" do
          before do
            @fog_file = @storage.store!(CarrierWave::SanitizedFile.new(StringIO.new('')))
          end

          it "returns true" do
            expect(@fog_file.empty?).to be true
          end
        end
      end
    end
  end
end
