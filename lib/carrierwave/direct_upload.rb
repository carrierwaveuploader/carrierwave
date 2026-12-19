module CarrierWave
  ##
  # What a client needs to upload a file straight into the cache. See
  # CarrierWave::Uploader::DirectUpload#direct_upload.
  #
  class DirectUpload
    attr_reader :url, :method, :headers, :cache_name, :error

    def initialize(url: nil, cache_name: nil, headers: {}, method: 'PUT', error: nil)
      @url = url
      @cache_name = cache_name
      @headers = headers
      @method = method
      @error = error
    end

    def to_h
      return { error: error } if error

      { url: url, method: method, headers: headers, cache_name: cache_name }
    end
  end # DirectUpload
end # CarrierWave
