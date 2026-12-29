require 'spec_helper'

describe CarrierWave::Downloader::Base do
  let(:uploader_class) { Class.new(CarrierWave::Uploader::Base) }
  let(:uploader) { uploader_class.new }
  let(:file) { File.read(file_path("test.jpg")) }
  let(:filename) { "test.jpg" }
  let(:uri) { "http://www.example.com/#{URI::DEFAULT_PARSER.escape(filename)}" }

  subject { CarrierWave::Downloader::Base.new(uploader) }

  context "with net-http before 0.10.0, which holds headers of any size" do
    before do
      allow(subject).to receive(:refuse_unbounded_headers!).and_call_original
      hide_const('Net::HTTPResponse::MAX_RESPONSE_HEADER_LENGTH')
    end

    it "refuses to download, saying what to add" do
      request = stub_request(:get, 'http://www.example.com/test.jpg').to_return(body: 'x')

      expect { subject.download('http://www.example.com/test.jpg') }
        .to raise_error(RuntimeError, /gem "net-http", ">= 0.10.0"/)
      expect(request).not_to have_been_requested
    end
  end

  context "with unicode symbols in URL" do
    let(:filename) { "юникод.jpg" }
    before do
      stub_request(:get, uri).to_return(body: file)
    end

    let(:remote_file) { subject.download(uri) }

    it "downloads a file" do
      expect(remote_file).to be_an_instance_of(CarrierWave::Downloader::RemoteFile)
    end

    it "sets the filename to the file's decoded sanitized filename" do
      expect(remote_file.original_filename).to eq(filename)
    end
  end

  context "with equal and colons in the query path" do
    let(:query) { 'test=query&with=equal&before=colon:param' }
    let(:uri) { "https://example.com/#{filename}?#{query}" }
    before do
      stub_request(:get, uri).to_return(body: file)
    end

    it "leaves colon in resulting URI" do
      expect(subject.process_uri(uri).query).to eq query
    end

    it "downloads a file" do
      expect(subject.download(uri).file.read).to eq file
    end
  end

  context "with internationalized domain name" do
    let(:uri) { "https://ドメイン名例.jp/test.jpg" }
    before do
      stub_request(:get, 'https://xn--eckwd4c7cu47r2wf.jp/test.jpg').to_return(body: file)
      allow(Resolv).to receive(:getaddresses).with('xn--eckwd4c7cu47r2wf.jp').and_return(['1.2.3.4'])
    end

    it "downloads a file" do
      expect(subject.download(uri).file.read).to eq file
    end
  end

  context "with non-ascii characters in the query and the fragment" do
    let(:uri) { "http://example.com/test.jpg?q=А#あああ" }
    before do
      stub_request(:get, "http://example.com/test.jpg?q=%D0%90").to_return(body: file)
    end

    it "downloads a file" do
      expect(subject.download(uri).file.read).to eq file
    end
  end

  context 'with request headers' do
    let(:authentication_headers) do
      {
        'Accept'=>'*/*',
        'Accept-Encoding'=>'gzip;q=1.0,deflate;q=0.6,identity;q=0.3',
        'User-Agent'=>"CarrierWave/#{CarrierWave::VERSION}",
        'Authorization'=>'Bearer QWE'
      }
    end
    before do
      stub_request(:get, uri).
        with(:headers => authentication_headers).
        to_return(body: file)
    end

    it 'pass custom headers to request' do
      expect(subject.download(uri, { 'Authorization' => 'Bearer QWE' }).file.read).to eq file
    end
  end

  context "with missing file" do
    before do
      stub_request(:get, uri).to_return(status: 404)
    end

    it "raises an error when trying to download a missing file" do
      expect{ subject.download(uri) }.to raise_error(CarrierWave::DownloadError)
    end

    it "doesn't obscure original exception message" do
      expect { subject.download(uri) }.to raise_error(CarrierWave::DownloadError, /could not download file: 404/)
    end
  end

  context "with server error" do
    before do
      stub_request(:get, uri).to_return(status: 500)
    end

    it "raises an error when trying to download" do
      expect{ subject.download(uri) }.to raise_error(CarrierWave::DownloadError)
    end

    it "doesn't obscure original exception message" do
      expect { subject.download(uri) }.to raise_error(CarrierWave::DownloadError, /could not download file: 500/)
    end
  end

  context "with a url that contains space" do
    let(:filename) { "my test.jpg" }
    before do
      stub_request(:get, uri).to_return(body: file)
    end

    it "accepts spaces in the url" do
      expect(subject.download(uri).original_filename).to eq filename
    end
  end

  context "with redirects" do
    let(:another_uri) { 'http://example.com/redirected.jpg' }
    before do
      stub_request(:get, uri).
        to_return(status: 301, body: "Redirecting", headers: { "Location" => another_uri })
      stub_request(:get, /redirected.jpg/).to_return(body: file)
    end

    it "retrieves redirected file" do
      expect(subject.download(uri).file.read).to eq file
    end

    it "extracts filename from the url after redirection" do
      expect(subject.download(uri).original_filename).to eq 'redirected.jpg'
    end
  end

  context "with SSRF prevention" do
    before do
      stub_request(:get, 'http://169.254.169.254/').to_return(body: file)
      stub_request(:get, 'http://127.0.0.1/').to_return(body: file)
    end

    it "prevents accessing local files" do
      expect { subject.download('/etc/passwd') }.to raise_error(CarrierWave::DownloadError)
      expect { subject.download('file:///etc/passwd') }.to raise_error(CarrierWave::DownloadError)
    end

    it "prevents accessing internal addresses" do
      expect { uploader.download!("http://169.254.169.254/") }.to raise_error CarrierWave::DownloadError
      expect { uploader.download!("http://lvh.me/") }.to raise_error CarrierWave::DownloadError
    end
  end

  context 'with download_retry_count' do
    before do
      stub_request(:get, uri).to_return({ status: 503 }, { status: 200 })
    end
    let(:instance) { described_class.new(uploader) }
    subject { instance.download uri }
    context 'when download_retry_count == 0 ' do
      before do
        uploader.download_retry_count = 0
      end
      it 'throws an exception' do
        expect { subject }.to raise_error CarrierWave::DownloadError
      end
    end

    context 'when download_retry_count > 0' do
      before do
        uploader.download_retry_count = 1
        uploader.download_retry_wait_time = 0.01
      end
      it 'does not throw an exception' do
        expect { subject }.not_to raise_error
      end
    end
  end

  context 'when actually downloading a file' do
    let(:uri) { 'https://raw.githubusercontent.com/carrierwaveuploader/carrierwave/master/spec/fixtures/test.jpg' }
    before { WebMock.disable! }
    after { WebMock.enable! }

    it 'retrieves the body successfully' do
      expect(subject.download(uri).file.read).to eq 'this is stuff'
    end
  end

  describe '#process_uri' do
    it "returns an URI instance" do
      uri = "http://example.com/"
      expect(subject.process_uri(uri)).to be_an_instance_of(URI::HTTP)
    end

    it "converts a URL with internationalized domain name to Punycode URI" do
      uri = "http://ドメイン名例.jp/#{CGI.escape(filename)}"
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq 'http://xn--eckwd4c7cu47r2wf.jp/test.jpg'
    end

    it "parses but not escape already escaped uris" do
      uri = 'http://example.com/%5B.jpg'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq(uri)
    end

    it "does not perform normalization on path when not necessary" do
      uri = 'http://example.com/o%CC%88.png'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq(uri)
    end

    it "parses but not escape uris with query-string-only characters not needing escaping" do
      uri = 'http://example.com/?foo[]=bar'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq(uri)
    end

    it "escapes and parse unescaped uris" do
      uri = 'http://example.com/ %[].jpg'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq('http://example.com/%20%25%5B%5D.jpg')
    end

    it "parses but not escape uris with query-string characters representing urls not needing escaping " do
      uri = 'http://example.com/?src0=https%3A%2F%2Fi.vimeocdn.com%2Fvideo%2F1234_1280x720.jpg'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq(uri)
    end

    it "escapes and parse brackets in uri paths without harming the query string" do
      uri = 'http://example.com/].jpg?test[]'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq('http://example.com/%5D.jpg?test[]')
    end

    it "escapes and parse unescaped characters in path" do
      uri = 'http://example.com/あああ.jpg'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq('http://example.com/%E3%81%82%E3%81%82%E3%81%82.jpg')
    end

    it "escapes and parse unescaped characters in query string" do
      uri = 'http://example.com/?q=あああ'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq('http://example.com/?q=%E3%81%82%E3%81%82%E3%81%82')
    end

    it "escapes and parse unescaped characters in the fragment" do
      uri = 'http://example.com/#あああ'
      processed = subject.process_uri(uri)
      expect(processed.to_s).to eq('http://example.com/#%E3%81%82%E3%81%82%E3%81%82')
    end

    it "throws an exception on bad uris" do
      uri = '~http:'
      expect { subject.process_uri(uri) }.to raise_error(CarrierWave::DownloadError)
    end
  end

  describe "ssrf_filter" do
    before { stub_request(:get, uri).to_return(body: file) }

    it "refuses to download with a version which cannot bound what a download reads", :ssrf_filter_refusal do
      stub_const("SsrfFilter::VERSION", "1.0.8")
      expect(SsrfFilter).not_to receive(:get)
      expect { subject.download(uri) }.to raise_error(CarrierWave::DownloadError, /ssrf_filter 1.1 or later/)
    end
  end

  describe 'bounds on a download' do
    let(:uploader_class) do
      Class.new(CarrierWave::Uploader::Base) do
        def size_range
          0..1024
        end
      end
    end

    it 'refuses a body larger than size_range allows' do
      stub_request(:get, uri).to_return(body: 'x' * 1025)
      expect { subject.download(uri) }.to raise_error(CarrierWave::IntegrityError, /less than 1 KB/)
    end

    it 'refuses a Content-Length larger than size_range allows before reading the body' do
      stub_request(:get, uri).to_return(body: 'x', headers: { 'Content-Length' => '1025' })
      expect { subject.download(uri) }.to raise_error(CarrierWave::IntegrityError, /less than 1 KB/)
    end

    it 'accepts a body as large as size_range allows' do
      stub_request(:get, uri).to_return(body: 'x' * 1024)
      expect(subject.download(uri).read.bytesize).to eq 1024
    end

    it 'does not retry a body which is too large' do
      uploader.download_retry_count = 1
      uploader.download_retry_wait_time = 0
      request = stub_request(:get, uri).to_return(body: 'x' * 1025)
      expect { subject.download(uri) }.to raise_error(CarrierWave::IntegrityError)
      expect(request).to have_been_requested.once
    end

    it 'refuses a body larger than size_range allows without SSRF protection' do
      uploader.skip_ssrf_protection = true
      WebMock.stub_request(:get, uri).to_return(body: 'x' * 1025)
      expect { subject.download(uri) }.to raise_error(CarrierWave::IntegrityError, /less than 1 KB/)
    end

    context 'without size_range' do
      let(:uploader_class) { Class.new(CarrierWave::Uploader::Base) }
      before { stub_const('CarrierWave::Downloader::Base::DEFAULT_MAX_SIZE', 2048) }

      it 'refuses a body larger than the default maximum' do
        stub_request(:get, uri).to_return(body: 'x' * 2049)
        expect { subject.download(uri) }.to raise_error(CarrierWave::IntegrityError, /less than 2 KB/)
      end

      it 'accepts a body as large as the default maximum' do
        stub_request(:get, uri).to_return(body: 'x' * 2048)
        expect(subject.download(uri).read.bytesize).to eq 2048
      end
    end

    context 'with a server' do
      let(:server) { TCPServer.new('127.0.0.1', 0) }
      let(:uri) { "http://127.0.0.1:#{server.addr[1]}/test.jpg" }
      let(:sent) { [] }
      let(:endless) { Enumerator.new { |y| loop { y << 'x' * 512 } } }
      let(:trickle) do
        Enumerator.new do |y|
          loop do
            y << 'x'
            sleep 0.05
          end
        end
      end

      # Answers requests by writing what the block yields, until the client goes away
      def serve(&respond)
        sent = self.sent
        Thread.new do
          loop do
            client = server.accept
            # Otherwise the kernel takes megabytes before the client gets to read them
            client.setsockopt(Socket::SOL_SOCKET, Socket::SO_SNDBUF, 16 * 1024)
            begin
              client.readpartial(4096)
              respond.call(lambda do |data|
                client.write data
                sent << data.bytesize
              end)
            rescue IOError, SystemCallError
              # The client stopped reading
            ensure
              client.close
            end
          end
        end
      end

      def chunked(write, chunks)
        chunks.each { |chunk| write.call "#{chunk.bytesize.to_s(16)}\r\n#{chunk}\r\n" }
        write.call "0\r\n\r\n"
      end

      def expect_to_run_out_of_time
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        expect { subject.download(uri) }.to raise_error(CarrierWave::DownloadError, /took longer than/)
        expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1
      end

      before do
        WebMock.disable!
        # The server stands in for a public host
        allow(SsrfFilter).to receive(:unsafe_ip_address?).and_return(false)
        allow(subject).to receive(:time_limit).with(1024).and_return(0.2)
      end
      after do
        WebMock.enable!
        server.close
        @thread&.kill
      end

      [false, true].each do |skip|
        context "with skip_ssrf_protection #{skip}" do
          before { uploader.skip_ssrf_protection = skip }

          it 'stops reading a body which does not end once it goes over size_range' do
            @thread = serve do |write|
              write.call "HTTP/1.1 200 OK\r\nContent-Type: image/jpeg\r\nTransfer-Encoding: chunked\r\n\r\n"
              chunked(write, endless)
            end
            expect { subject.download(uri) }.to raise_error(CarrierWave::IntegrityError)
            expect(sent.sum).to be < 1024 * 1024
          end

          it 'stops reading a body which comes in too slowly' do
            @thread = serve do |write|
              write.call "HTTP/1.1 200 OK\r\nContent-Type: image/jpeg\r\nTransfer-Encoding: chunked\r\n\r\n"
              chunked(write, trickle)
            end
            expect_to_run_out_of_time
          end

          it 'stops reading headers which come in too slowly' do
            @thread = serve do |write|
              write.call "HTTP/1.1 200 OK\r\nX-Slow: "
              trickle.each { |byte| write.call byte }
            end
            expect_to_run_out_of_time
          end

          it 'stops reading interim responses which do not end' do
            @thread = serve do |write|
              loop do
                write.call "HTTP/1.1 100 Continue\r\n\r\n"
                sleep 0.05
              end
            end
            expect_to_run_out_of_time
          end

          context 'with net-http 0.10 or later', if: defined?(Net::HTTPResponse::MAX_RESPONSE_HEADER_LENGTH) do
            it 'refuses headers too large to hold' do
              @thread = serve do |write|
                write.call "HTTP/1.1 200 OK\r\nX-Big: "
                endless.each { |chunk| write.call chunk }
              end
              expect { subject.download(uri) }.to raise_error(CarrierWave::DownloadError) { |e| expect(e.message).not_to match(/took longer than/) }
              expect(sent.sum).to be < 4 * 1024 * 1024
            end

            it 'refuses interim responses which do not end' do
              @thread = serve do |write|
                loop { write.call "HTTP/1.1 100 Continue\r\n\r\n" * 100 }
              end
              expect { subject.download(uri) }.to raise_error(CarrierWave::DownloadError) { |e| expect(e.message).not_to match(/took longer than/) }
            end
          end

          it 'stops reading a redirect which comes in too slowly' do
            @thread = serve do |write|
              write.call "HTTP/1.1 302 Found\r\nLocation: #{uri}\r\nTransfer-Encoding: chunked\r\n\r\n"
              chunked(write, trickle)
            end
            expect_to_run_out_of_time
          end

          it 'does not try again once out of time' do
            uploader.download_retry_count = 1
            uploader.download_retry_wait_time = 0
            @thread = serve do |write|
              write.call "HTTP/1.1 200 OK\r\nX-Slow: "
              trickle.each { |byte| write.call byte }
            end
            expect(subject).not_to receive(:sleep)
            expect_to_run_out_of_time
          end
        end
      end
    end
  end

  describe '#time_limit' do
    it 'gives 10 seconds plus one for every MiB the download may read' do
      expect(subject.time_limit(50 * 1024 * 1024)).to eq 60
    end
  end

  describe "#skip_ssrf_protection?" do
    context "when ssrf_protection is skipped" do
      let(:uri) { 'http://localhost/test.jpg' }
      before do
        WebMock.stub_request(:get, uri).to_return(body: file)
        allow(subject).to receive(:skip_ssrf_protection?).and_return(true)
      end

      it "allows local request to be made" do
        expect(subject.download(uri).read).to eq 'this is stuff'
      end
    end

    context 'skip_ssrf_protection configuration' do
      it 'defaults to false' do
        expect(subject.skip_ssrf_protection?(uri)).to be_falsey
      end

      it 'can be configured by skip_ssrf_protection config' do
        uploader.skip_ssrf_protection = true
        expect(subject.skip_ssrf_protection?(uri)).to be_truthy
      end
    end
  end
end
