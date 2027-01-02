require 'spec_helper'
require 'tmpdir'

RSpec.describe CarrierWave::Uploader::Base, 'with an overridden filename' do
  let(:uploader_class) do
    Class.new(described_class) do
      storage :file
      store_dir 'uploads'
      cache_dir 'uploads/tmp'

      def filename
        super&.reverse
      end
    end
  end

  let(:uploader) { uploader_class.new }
  let(:fixture_dir) { File.expand_path('../fixtures', __dir__) }
  let(:original) { File.join(fixture_dir, 'bork.txt') }

  around do |example|
    Dir.mktmpdir do |root|
      uploader_class.root(root)
      example.run
    end
  end

  def store(path)
    File.open(path, 'rb') { |file| uploader.store!(file) }
  end

  def expect_file_to_match(path, source)
    expect(File.binread(File.join(uploader.root, path))).to eq(File.binread(source))
  end

  it 'stores a file under the overridden name' do
    store(original)

    expect_file_to_match('uploads/txt.krob', original)
  end

  it 'uses the overridden filename of each successive upload' do
    store(original)
    expect_file_to_match('uploads/txt.krob', original)

    next_file = File.join(fixture_dir, 'bork.json')
    store(next_file)
    expect_file_to_match('uploads/nosj.krob', next_file)
  end

  it 'uses the original name in the cache and the overridden name in storage' do
    File.open(original, 'rb') { |file| uploader.cache!(file) }

    expect_file_to_match(File.join('uploads/tmp', uploader.cache_name), original)
    expect(File.basename(uploader.cache_name)).to eq('bork.txt')
    expect(File.exist?(File.join(uploader.root, 'uploads/txt.krob'))).to be(false)

    uploader.store!
    expect_file_to_match('uploads/txt.krob', original)
  end

  it 'uses the overridden name when storing a previously cached file' do
    File.open(original, 'rb') { |file| uploader.cache!(file) }
    cached_uploader = uploader_class.new

    cached_uploader.retrieve_from_cache!(uploader.cache_name)
    cached_uploader.store!

    expect_file_to_match('uploads/txt.krob', original)
  end
end
