# An app asking a person to approve it (OAuth 2.1's authorization request, with PKCE). It's checked when the approval
# page opens, and again when the person answers, since the answer carries it back in the form.
class OauthAuthorizationRequest
  FIELDS = %i[ client_id redirect_uri response_type code_challenge code_challenge_method state resource scope ].freeze
  STATE_LENGTH = 2_000

  attr_reader :client, :fields

  # resources is the addresses an app may ask to use its tokens at: the MCP server's.
  def initialize(fields, resources:)
    @fields = FIELDS.index_with { fields[it].to_s }
    @resources = resources
    @client = OauthClient.identify(@fields[:client_id]) if @fields[:client_id].present?
  rescue OauthClientMetadata::Error => error
    @client_problem = error.message
  end

  # Why the person can't be sent back to the app: there's no such app, its details can't be read, or it asked to send
  # them somewhere it didn't register. Then the page says so instead of redirecting anywhere.
  def unreturnable_reason
    if @client_problem
      @client_problem
    elsif client.nil?
      "This app isn’t registered with Goldcrest. Start connecting it again from the app."
    elsif redirect_uri.nil?
      "The app asked to send you somewhere it didn’t register. Start connecting it again from the app."
    end
  end

  def redirect_uri
    requested = fields[:redirect_uri].presence
    return client.redirect_uris.first if requested.nil? && client.redirect_uris.one?

    requested if client.redirect_uri?(requested)
  end

  # What's wrong with the request, as an OAuth error code and description to send back to the app, or nil.
  def error
    if fields[:response_type] != "code"
      [ "unsupported_response_type", "Only the authorization code flow is supported." ]
    elsif !pkce?
      [ "invalid_request", "Send a PKCE code_challenge with code_challenge_method S256." ]
    elsif !resource?
      [ "invalid_target", "This server's only resource is its MCP endpoint." ]
    elsif fields[:state].length > STATE_LENGTH
      [ "invalid_request", "state is too long." ]
    end
  end

  # The app's redirect address with the answer added, and the app's state echoed back.
  def redirect_url(**answer)
    uri = URI.parse(redirect_uri)
    answer = answer.merge(state: fields[:state].presence).compact.transform_keys(&:to_s)
    uri.query = URI.encode_www_form(URI.decode_www_form(uri.query.to_s) + answer.to_a)
    uri.to_s
  end

  # What the approval form carries back. It names the redirect address even if the app left it out, so the person goes
  # where the page said, or nowhere if the app's addresses change before they answer.
  def answer_fields
    fields.merge(redirect_uri:)
  end

  def destination
    client.redirect_destination(redirect_uri)
  end

  # Whether the answer goes to a program on the person's own computer. Any program there can listen for it, whatever
  # app it says it is.
  def loopback?
    OauthClient.loopback?(redirect_uri)
  end

  private
    def pkce?
      fields[:code_challenge_method] == "S256" && fields[:code_challenge].match?(OauthAuthorizationCode::PKCE_FORMAT)
    end

    def resource?
      fields[:resource].empty? || @resources.include?(fields[:resource].chomp("/"))
    end
end
