require "net/http"

# Reads a small document from an https address someone else chose, without letting them reach anything on the server's
# own network (SSRF). The host is looked up once and the connection goes to the address that was checked, so a name
# that changes between the two can't slip past. Redirects aren't followed, since they could lead anywhere.
class PublicFetch
  PORT = 443
  # For the whole request, so a site that answers a byte at a time can't hold a web thread.
  DEADLINE = 8.seconds
  STEP_TIMEOUT = 4.seconds
  # The global unicast range is the only public part of IPv6, apart from the blocks in it listed below.
  PUBLIC_IPV6 = IPAddr.new("2000::/3")
  # Private, local, shared, documentation, benchmarking, multicast and reserved ranges, and IPv6 ranges that wrap an
  # IPv4 address (IANA's special-purpose address registries).
  SPECIAL_RANGES = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24
    192.88.99.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
    2001::/23 2001:db8::/32 2002::/16 3fff::/20
  ].map { IPAddr.new(it) }.freeze
  NETWORK_ERRORS = [ Timeout::Error, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError,
    Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, IPAddr::Error, URI::InvalidURIError ].freeze

  class Error < StandardError; end

  Response = Data.define(:body, :cache_control)

  def self.public_address?(address)
    ip = IPAddr.new(address)
    (ip.ipv4? || PUBLIC_IPV6.include?(ip)) && SPECIAL_RANGES.none? { it.include?(ip) }
  end

  def get(url, max_bytes:)
    uri = URI.parse(url)
    raise Error, "only https on port #{PORT} is allowed" unless uri.is_a?(URI::HTTPS) && uri.port == PORT

    Timeout.timeout(DEADLINE) do
      connection(uri, public_address(uri.hostname)).start do |http|
        # Uncompressed, so the size limit counts what's read.
        http.request(Net::HTTP::Get.new(uri, "Accept" => "application/json", "Accept-Encoding" => "identity", "User-Agent" => "Goldcrest")) do |response|
          raise Error, "HTTP #{response.code}" unless response.is_a?(Net::HTTPOK)

          return Response.new(body: read(response, max_bytes), cache_control: response["Cache-Control"].to_s)
        end
      end
    end
  rescue *NETWORK_ERRORS => error
    raise Error, error.class.name
  end

  private
    def public_address(host)
      addresses(host).find { self.class.public_address?(it) } || raise(Error, "no public address")
    end

    def addresses(host)
      Addrinfo.getaddrinfo(host, PORT, nil, :STREAM).map(&:ip_address)
    end

    # The certificate is still checked against the host's name. The nil turns off any proxy in the environment, which
    # would look the name up again itself.
    def connection(uri, address)
      Net::HTTP.new(uri.hostname, uri.port, nil).tap do |http|
        http.ipaddr = address
        http.use_ssl = true
        http.open_timeout = http.read_timeout = STEP_TIMEOUT
        http.max_retries = 0
      end
    end

    def read(response, max_bytes)
      body = +""
      response.read_body do |chunk|
        body << chunk
        raise Error, "longer than #{max_bytes} bytes" if body.bytesize > max_bytes
      end
      body
    end
end
