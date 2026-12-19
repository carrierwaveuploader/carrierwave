require 'spec_helper'

describe CarrierWave::Uploader do
  let(:uploader_class) { Class.new(CarrierWave::Uploader::Base) }
  let(:uploader) { uploader_class.new }
  let(:cache_storage) { double('a cache storage') }

  def signed(cache_name)
    CarrierWave::DirectUpload.new(url: 'https://example.com/signed', headers: { 'X-Signed' => 'yes' }, cache_name: cache_name)
  end

  before do
    allow(cache_storage).to receive(:direct_upload) { |_path, cache_name:, **| signed(cache_name) }
    allow(uploader).to receive(:cache_storage).and_return(cache_storage)
  end

  describe '#direct_upload' do
    it "tells where and how to upload, and under which name to hand the file back" do
      upload = uploader.direct_upload(filename: 'bork.txt')

      expect(upload.url).to eq('https://example.com/signed')
      expect(upload.method).to eq('PUT')
      expect(upload.headers).to eq({ 'X-Signed' => 'yes' })
      expect(upload.cache_name).to match(%r{\A[\d]+\-[\d]+\-[\d]+\-[\d]{4}/bork\.txt\z})
      expect(upload.to_h.keys).to eq([:url, :method, :headers, :cache_name])
    end

    it "has the file uploaded to where the cache expects it" do
      expect(cache_storage).to receive(:direct_upload) do |path, cache_name:, **|
        expect(path).to eq(uploader.send(:cache_path))
        signed(cache_name)
      end

      upload = uploader.direct_upload(filename: 'bork.txt')

      expect(upload.cache_name).to eq(uploader.cache_name)
    end

    it "sanitizes the given filename" do
      upload = uploader.direct_upload(filename: '../so me.txt')

      expect(upload.cache_name).to end_with('/so_me.txt')
    end

    it "rejects a filename which leaves nothing to store under" do
      [nil, '', ' '].each do |filename|
        expect { uploader.direct_upload(filename: filename) }.to raise_error(CarrierWave::InvalidParameter)
      end
    end

    it "gives a new cache id to every upload" do
      names = 2.times.map { uploader.direct_upload(filename: 'bork.txt').cache_name }

      expect(names.first).not_to eq(names.last)
    end

    context "when the uploader says which extensions it takes" do
      before { uploader_class.class_eval { def extension_allowlist; %w[jpg]; end } }

      it "refuses a filename it wouldn't store, before the client uploads anything" do
        upload = uploader.direct_upload(filename: 'bork.txt')

        expect(upload.error).to include('txt')
        expect(upload.url).to be_nil
        expect(upload.to_h).to eq({ error: upload.error })
      end

      it "goes ahead with one it would" do
        expect(uploader.direct_upload(filename: 'bork.jpg').cache_name).to end_with('/bork.jpg')
      end
    end

    context "when the uploader has versions" do
      before { uploader_class.version(:thumb) }

      it "refuses, as nothing would create them" do
        expect { uploader.direct_upload(filename: 'bork.txt') }.to raise_error(RuntimeError, /thumb/)
      end
    end

    context "when the uploader processes what it stores" do
      before { uploader_class.process :do_something }

      it "refuses, as the processing would be skipped" do
        expect { uploader.direct_upload(filename: 'bork.txt') }.to raise_error(RuntimeError, /processing/)
      end

      it "goes ahead when processing is disabled anyway" do
        uploader_class.enable_processing = false

        expect(uploader.direct_upload(filename: 'bork.txt').cache_name).to end_with('/bork.txt')
      end
    end

    context "when the uploader checks the dimensions" do
      before do
        uploader_class.class_eval do
          def width_range
            1..4000
          end
        end
      end

      it "refuses, as the check needs the whole image" do
        expect { uploader.direct_upload(filename: 'bork.jpg') }.to raise_error(RuntimeError, /dimensions/)
      end
    end

    context "when the cache is not a storage which can be uploaded to" do
      it "says so" do
        allow(uploader).to receive(:cache_storage).and_call_original

        expect { uploader.direct_upload(filename: 'bork.txt') }
          .to raise_error(NotImplementedError, /CarrierWave::Storage::File/)
      end
    end
  end
end
