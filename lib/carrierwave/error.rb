module CarrierWave
  class UploadError < StandardError; end
  class IntegrityError < UploadError; end
  class InvalidParameter < UploadError; end
  class ProcessingError < UploadError; end
  class DownloadError < UploadError; end
  class UnknownStorageError < StandardError; end
  class UnsafeAllowlistError < StandardError; end
  class FilenameNotReproducible < StandardError; end
end
