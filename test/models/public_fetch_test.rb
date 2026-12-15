require "test_helper"

class PublicFetchTest < ActiveSupport::TestCase
  HOST = "app.example".freeze

  # Sends every host to a server on this computer, and trusts its certificate.
  class LocalFetch < PublicFetch
    def initialize(store)
      super()
      @store = store
    end

    private
      def public_address(_host) = "127.0.0.1"
      def connection(...) = super.tap { it.cert_store = @store }
  end

  # Gives a host the addresses a name server might.
  class ResolvingFetch < PublicFetch
    attr_reader :connected_to

    def initialize(*addresses)
      super()
      @addresses = addresses
    end

    private
      def addresses(_host) = @addresses

      def connection(_uri, address)
        @connected_to = address
        raise Errno::ECONNREFUSED
      end
  end

  test "knows public addresses from private, local and reserved ones" do
    %w[ 93.184.216.34 1.1.1.1 172.15.0.1 172.32.0.1 2606:4700::1111 2a00:1450:4001::200e ].each do |address|
      assert PublicFetch.public_address?(address), address
    end
    %w[ 0.0.0.0 10.0.0.5 100.64.0.1 127.0.0.1 169.254.169.254 172.16.0.1 192.168.1.1 198.18.0.1 224.0.0.1 255.255.255.255
      :: ::1 fe80::1 fd00::1 ff02::1 ::ffff:10.0.0.5 ::ffff:127.0.0.1 64:ff9b::a00:5 2002:a00:5:: 2001::1 2001:db8::1 ].each do |address|
      assert_not PublicFetch.public_address?(address), address
    end
  end

  test "connects only to the public address it checked" do
    fetch = ResolvingFetch.new("10.0.0.5", "93.184.216.34")
    assert_raises(PublicFetch::Error) { fetch.get("https://app.example/client.json", max_bytes: 100) }
    assert_equal "93.184.216.34", fetch.connected_to

    fetch = ResolvingFetch.new("10.0.0.5", "::1")
    assert_equal "no public address", assert_raises(PublicFetch::Error) { fetch.get("https://app.example/client.json", max_bytes: 100) }.message
    assert_nil fetch.connected_to
  end

  test "refuses addresses that are a private host, however they're written" do
    %w[ https://127.0.0.1/a https://[::1]/a https://2130706433/a https://0x7f.1/a https://[::ffff:169.254.169.254]/a ].each do |url|
      assert_raises(PublicFetch::Error, url) { PublicFetch.new.get(url, max_bytes: 100) }
    end
  end

  test "refuses anything but https on its usual port" do
    %w[ http://app.example/a https://app.example:8443/a ftp://app.example/a file:///etc/passwd ].each do |url|
      assert_match(/only https/, assert_raises(PublicFetch::Error) { ResolvingFetch.new("93.184.216.34").get(url, max_bytes: 100) }.message)
    end
    assert_raises(PublicFetch::Error) { PublicFetch.new.get("not a url", max_bytes: 100) }
  end

  test "reads a document over TLS, asking for the host by name" do
    answer = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nCache-Control: max-age=60\r\n\r\n{}"
    request = serving(answer) do |fetch, url|
      assert_equal PublicFetch::Response.new(body: "{}", cache_control: "max-age=60"), fetch.get(url, max_bytes: 2)
    end
    assert_match(%r{\AGET /client\.json HTTP/1\.1}, request)
    assert_match(/^Host: app\.example/, request)
  end

  test "turns away redirects, errors, long documents and other hosts' certificates" do
    { "HTTP/1.1 302 Found\r\nLocation: https://10.0.0.5/\r\nContent-Length: 0\r\n\r\n" => "HTTP 302",
      "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n" => "HTTP 404",
      "HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\n#{"a" * 11}" => "longer than 10 bytes",
      "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n#{"a" * 11}" => "longer than 10 bytes",
      "nonsense\r\n\r\n" => "Net::HTTPBadResponse" }.each do |answer, message|
      serving(answer) { |fetch, url| assert_equal message, assert_raises(PublicFetch::Error) { fetch.get(url, max_bytes: 10) }.message }
    end

    serving("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n", certificate_for: "other.example") do |fetch, url|
      assert_equal "OpenSSL::SSL::SSLError", assert_raises(PublicFetch::Error) { fetch.get(url, max_bytes: 10) }.message
    end
  end

  test "gives up on a site that keeps it waiting" do
    stub_const(PublicFetch, :DEADLINE, 0.3) do
      serving("HTTP/1.1 200 OK\r\n", hang: true) do |fetch, url|
        assert_match(/Timeout/, assert_raises(PublicFetch::Error) { fetch.get(url, max_bytes: 10) }.message)
      end
    end
  end

  private
    # Answers one request from a TLS server on this computer, and returns what it was asked.
    def serving(answer, certificate_for: HOST, hang: false)
      certificate, key = self_signed(certificate_for)
      context = OpenSSL::SSL::SSLContext.new.tap { it.cert, it.key = certificate, key }
      tcp = TCPServer.new("127.0.0.1", 0)
      server = OpenSSL::SSL::SSLServer.new(tcp, context)
      received = +""
      thread = Thread.new do
        socket = server.accept
        while (line = socket.gets) && line != "\r\n" do received << line end
        socket.write answer
        hang ? sleep : socket.close
      rescue OpenSSL::SSL::SSLError, SystemCallError
        nil # The client hung up, as some of these tests mean it to.
      end
      port = tcp.addr[1]
      stub_const(PublicFetch, :PORT, port) { yield LocalFetch.new(OpenSSL::X509::Store.new.tap { it.add_cert(certificate) }), "https://#{HOST}:#{port}/client.json" }
      received
    ensure
      thread&.kill&.join
      tcp&.close
    end

    def self_signed(host)
      key = OpenSSL::PKey::EC.generate("prime256v1")
      certificate = OpenSSL::X509::Certificate.new
      certificate.version, certificate.serial = 2, 1
      certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse("/CN=#{host}")
      certificate.public_key = key
      certificate.not_before, certificate.not_after = 1.hour.ago, 1.hour.from_now
      extensions = OpenSSL::X509::ExtensionFactory.new(certificate, certificate)
      certificate.add_extension(extensions.create_extension("basicConstraints", "CA:TRUE", true))
      certificate.add_extension(extensions.create_extension("subjectAltName", "DNS:#{host}"))
      [ certificate.sign(key, "SHA256"), key ]
    end
end
