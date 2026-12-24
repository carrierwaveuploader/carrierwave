require 'spec_helper'

describe CarrierWave::Test::Matchers do
  let(:file) { CarrierWave::SanitizedFile.new(file_path('new_dir', 'test.txt')) }

  before do
    FileUtils.mkdir_p(file_path('new_dir'))
    File.write(file_path('new_dir', 'test.txt'), 'test')
    File.chmod(0o644, file_path('new_dir', 'test.txt'))
    File.chmod(0o700, file_path('new_dir'))
  end

  after { FileUtils.rm_rf(file_path('new_dir')) }

  describe '#have_permissions' do
    it 'describes a mismatch of a SanitizedFile' do
      matcher = have_permissions(0o600)
      expect(matcher.matches?(file)).to be false
      expect(matcher.failure_message).to eq "expected #{file.path.inspect} to have permissions 600, but they were 644"
    end

    it 'describes a match of a SanitizedFile' do
      matcher = have_permissions(0o644)
      expect(matcher.matches?(file)).to be true
      expect(matcher.failure_message_when_negated).to eq "expected #{file.path.inspect} not to have permissions 644, but it did"
    end
  end

  describe '#have_directory_permissions' do
    it 'describes a mismatch with the permissions of the directory' do
      matcher = have_directory_permissions(0o755)
      expect(matcher.matches?(file)).to be false
      expect(matcher.failure_message).to eq "expected #{file_path('new_dir').inspect} to have permissions 755, but they were 700"
    end

    it 'describes a mismatch of an uploader with the permissions of the directory' do
      uploader = Class.new(CarrierWave::Uploader::Base).new
      uploader.cache!(File.open(file_path('test.jpg')))
      File.chmod(0o644, uploader.path)
      File.chmod(0o700, File.dirname(uploader.path))
      matcher = have_directory_permissions(0o755)
      expect(matcher.matches?(uploader)).to be false
      expect(matcher.failure_message).to eq "expected #{File.dirname(uploader.path).inspect} to have permissions 755, but they were 700"
    ensure
      FileUtils.rm_rf(public_path)
    end

    it 'describes a match with the directory' do
      matcher = have_directory_permissions(0o700)
      expect(matcher.matches?(file)).to be true
      expect(matcher.failure_message_when_negated).to eq "expected #{file_path('new_dir').inspect} not to have permissions 700, but it did"
    end
  end
end
