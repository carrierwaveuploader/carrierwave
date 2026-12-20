require 'spec_helper'

describe CarrierWave::Uploader do
  describe "callback isolation" do
    let(:content_checks) do
      [
        :check_allowlist_safety!,
        :check_extension_allowlist!,
        :check_extension_denylist!,
        :check_content_type_allowlist!,
        :check_content_type_denylist!,
        :check_size!,
        :refuse_dimension_check_of_direct_upload!,
        :check_dimensions!
      ]
    end

    let(:default_before_callbacks) { [:process!] }

    let(:uploader_class_1) { Class.new(CarrierWave::Uploader::Base) }
    let(:uploader_class_2) { Class.new(CarrierWave::Uploader::Base) }

    before { uploader_class_2.before(:cache, :before_cache_callback) }

    it { expect(uploader_class_1._before_callbacks[:cache]).to eq(default_before_callbacks) }

    it { expect(uploader_class_1._before_callbacks[:stage]).to eq(content_checks) }

    it { expect(uploader_class_2._before_callbacks[:cache]).to eq(default_before_callbacks + [:before_cache_callback]) }

    it "doesn't inherit the uploader 2 callback" do
      expect(uploader_class_1._before_callbacks[:cache]).to eq(default_before_callbacks)
    end
  end
end
