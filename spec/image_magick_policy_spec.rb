require 'spec_helper'

describe CarrierWave::ImageMagickPolicy do
  let(:directory) { described_class::DIRECTORY }

  around do |example|
    env = ENV["MAGICK_CONFIGURE_PATH"]
    cli_env = MiniMagick.cli_env if MiniMagick.respond_to?(:cli_env=)
    applied_before_rmagick = described_class.instance_variable_get(:@applied_before_rmagick)
    begin
      example.run
    ensure
      ENV["MAGICK_CONFIGURE_PATH"] = env
      MiniMagick.cli_env = cli_env if MiniMagick.respond_to?(:cli_env=)
      described_class.instance_variable_set(:@applied_before_rmagick, applied_before_rmagick)
      CarrierWave::Uploader::Base.dangerously_trust_image_magick_policy = false
    end
  end

  describe ".apply" do
    it "puts its directory first in MAGICK_CONFIGURE_PATH, keeping the paths already there" do
      ENV["MAGICK_CONFIGURE_PATH"] = "/one#{File::PATH_SEPARATOR}/two"
      described_class.apply
      expect(ENV["MAGICK_CONFIGURE_PATH"]).to eq [directory, "/one", "/two"].join(File::PATH_SEPARATOR)
    end

    it "adds the directory once, however often it is applied" do
      ENV["MAGICK_CONFIGURE_PATH"] = nil
      2.times { described_class.apply }
      expect(ENV["MAGICK_CONFIGURE_PATH"]).to eq directory
    end

    context "with a MiniMagick which passes its cli_env", if: MiniMagick.respond_to?(:cli_env=) do
      it "puts the directory first in the path cli_env sets, which ImageMagick is given over ENV" do
        MiniMagick.cli_env = { "MAGICK_CONFIGURE_PATH" => "/rails" }
        described_class.apply
        expect(MiniMagick.cli_env["MAGICK_CONFIGURE_PATH"]).to eq [directory, "/rails"].join(File::PATH_SEPARATOR)
      end

      it "sets the path in cli_env from ENV where cli_env has none, as with a restricted env" do
        MiniMagick.cli_env = {}
        ENV["MAGICK_CONFIGURE_PATH"] = "/one"
        described_class.apply
        expect(MiniMagick.cli_env["MAGICK_CONFIGURE_PATH"]).to eq [directory, "/one"].join(File::PATH_SEPARATOR)
      end
    end

    it "leaves the path alone when the policy is trusted" do
      CarrierWave::Uploader::Base.dangerously_trust_image_magick_policy = true
      ENV["MAGICK_CONFIGURE_PATH"] = "/one"
      described_class.apply
      expect(ENV["MAGICK_CONFIGURE_PATH"]).to eq "/one"
    end

    describe "the policy" do
      before { described_class.apply }

      it "has no character ImageMagick would take as a quote, which drops the rules after it" do
        expect(File.read(File.join(directory, "policy.xml"))).not_to match(/['`]/)
      end

      it "has ImageMagick refuse a PDF" do
        expect { MiniMagick::Image.new(file_path("multi_page.pdf")).width }.to raise_error(MiniMagick::Error, /security policy/)
      end

      it "has ImageMagick refuse an image wider than its limit" do
        Dir.mktmpdir do |dir|
          wide = File.join(dir, "wide.png")
          Vips::Image.black(20_000, 1).write_to_file(wide)
          convert = MiniMagick::Tool.new("convert")
          convert << wide << File.join(dir, "out.png")
          expect { convert.call }.to raise_error(MiniMagick::Error, /exceeds.* limit/)
        end
      end
    end
  end

  describe ".apply_before_loading_rmagick" do
    it "raises when RMagick was loaded before the policy was applied" do
      stub_const("Magick", Module.new)
      described_class.instance_variable_set(:@applied_before_rmagick, nil)
      expect { described_class.apply_before_loading_rmagick }.to raise_error(RuntimeError, /#rmagick-was-loaded-first\z/)
    end

    it "does not raise once the policy was applied before RMagick was loaded" do
      stub_const("Magick", Module.new)
      described_class.instance_variable_set(:@applied_before_rmagick, true)
      expect { described_class.apply_before_loading_rmagick }.not_to raise_error
    end

    it "does not raise when the policy is trusted" do
      stub_const("Magick", Module.new)
      described_class.instance_variable_set(:@applied_before_rmagick, nil)
      CarrierWave::Uploader::Base.dangerously_trust_image_magick_policy = true
      expect { described_class.apply_before_loading_rmagick }.not_to raise_error
    end
  end
end
