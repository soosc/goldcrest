# The document an app publishes about itself, at the https address it uses as its client_id (OAuth Client ID Metadata
# Documents). Reading it stands in for registering: the app's site vouches for its name and redirect addresses.
class OauthClientMetadata
  URL_LENGTH = 1_000
  # The most the draft recommends reading.
  MAX_BYTES = 5.kilobytes
  # How long a document is kept, whatever its Cache-Control asks for.
  MIN_LIFETIME = 5.minutes
  MAX_LIFETIME = 1.hour

  # The document can't be read or used. The message is for the person connecting the app.
  class Error < StandardError; end

  class << self
    # Tests replace this, so they never reach the network.
    attr_writer :fetcher

    def fetcher
      @fetcher ||= PublicFetch.new
    end

    def fetch(url)
      raise Error, "The app’s client_id isn’t an address Goldcrest can read its details from." unless valid_url?(url)

      new(url, fetcher.get(url, max_bytes: MAX_BYTES))
    rescue PublicFetch::Error => error
      # The reason is only logged: on the page, it would tell people what the server can reach.
      Rails.logger.info { "Couldn't read OAuth client metadata from #{URI.parse(url).host}: #{error.message}" }
      raise Error, "Goldcrest couldn’t read the app’s details from #{URI.parse(url).host}. Try connecting it again in a few minutes."
    end

    # An https address with a path, without dot segments, a fragment or a user name.
    def valid_url?(url)
      uri = URI.parse(url)
      url.length <= URL_LENGTH && uri.is_a?(URI::HTTPS) && [ uri.host, uri.path ].all?(&:present?) &&
        [ uri.fragment, uri.userinfo ].none? && !uri.path.split("/").intersect?(%w[ . .. ])
    rescue URI::InvalidURIError
      false
    end
  end

  def initialize(url, response)
    @url = url
    @document = parse(response.body)
    @cache_control = response.cache_control
    check
  end

  def name
    @document["client_name"]
  end

  def redirect_uris
    @document["redirect_uris"]
  end

  def expires_at
    max_age = @cache_control.match?(/no-store|no-cache/i) ? 0 : @cache_control[/max-age=(\d{1,9})/i, 1].to_i
    max_age.clamp(MIN_LIFETIME.to_i, MAX_LIFETIME.to_i).seconds.from_now
  end

  private
    def parse(body)
      body = body.dup.force_encoding(Encoding::UTF_8)
      document = JSON.parse(body) if body.valid_encoding?
      document.is_a?(Hash) ? document : invalid("isn’t a JSON object")
    rescue JSON::ParserError
      invalid("isn’t JSON")
    end

    def check
      invalid("is for a different client_id") unless @document["client_id"] == @url
      invalid("has no client_name") unless name.is_a?(String) && name.present?
      invalid("has no list of redirect_uris") unless redirect_uris.is_a?(Array)
      invalid("says the app needs a secret or key to connect, which Goldcrest doesn’t support") unless public_client?
      invalid("doesn’t allow the authorization_code grant") unless Array(@document.fetch("grant_types", "authorization_code")).include?("authorization_code")
    end

    # Goldcrest's apps are public clients. One that prefers to sign in with a key, as ChatGPT does, is fine if it also
    # lists "none". Left out, the method is taken to be none: the documents can't carry a shared secret.
    def public_client?
      methods = Array(@document["token_endpoint_auth_method"]) + Array(@document["token_endpoint_auth_methods_supported"])
      !@document.key?("client_secret") && (methods.empty? || methods.include?("none"))
    end

    def invalid(problem)
      raise Error, "The app’s details at #{URI.parse(@url).host} can’t be used: the document #{problem}."
    end
end
