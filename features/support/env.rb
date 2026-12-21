$:.unshift File.expand_path(File.join('..', '..', 'lib'), File.dirname(__FILE__))

require File.join(File.dirname(__FILE__), 'activerecord')

require 'rspec'
require 'carrierwave'
require "webmock/cucumber"
require 'cucumber/rspec/doubles'

unless defined?(Net::HTTPResponse::MAX_RESPONSE_HEADER_LENGTH)
  # Ruby 2.5 and 2.6 cannot have net-http 0.10.0, without which a download raises,
  # so let the rest of what a download does be checked there
  Before do
    allow_any_instance_of(CarrierWave::Downloader::Base).to receive(:refuse_unbounded_headers!)
  end
end

# ssrf_filter 1.0, the latest Ruby 2.5 can have, cannot bound what a download reads, so a
# download through it is refused
if Gem::Version.new(SsrfFilter::VERSION) < Gem::Version.new('1.1')
  Before('@download') do
    skip_this_scenario('needs ssrf_filter 1.1 or later')
  end
end

def file_path( *paths )
  File.expand_path(File.join('..', *paths), File.dirname(__FILE__))
end

CarrierWave.root = file_path('public')

After do
  FileUtils.rm_rf(file_path("public"))
end
