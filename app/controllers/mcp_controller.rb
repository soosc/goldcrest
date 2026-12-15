# The Model Context Protocol endpoint, so AI tools can read the user's meetings. It speaks MCP's streamable HTTP
# transport without sessions or streams: each POST carries one JSON-RPC message and gets one JSON answer. Clients
# authenticate with a Bearer token: an OAuth access token from approving the app, or an API token, like the JSON API.
class McpController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  # A whole message, even a tools/call with long arguments, is far smaller than this.
  MAX_BODY = 1.megabyte

  rate_limit to: 120, within: 1.minute, with: -> { render_error(nil, -32_000, "Too many requests. Slow down and try again.", :too_many_requests) }

  before_action :check_origin
  before_action :authenticate, only: :create
  before_action :check_protocol_version, only: :create

  def create
    message = parse_message
    return if performed?

    response = Mcp::Server.new(user: Current.user, recording_url: ->(recording) { recording_url(recording) }).handle(message)

    if response
      render json: response
    else
      head :accepted
    end
  end

  # There are no sessions to open a stream on or to end.
  def unsupported
    headers["Allow"] = "POST"
    head :method_not_allowed
  end

  private
    def authenticate
      Current.api_token = authenticate_with_http_token { |token, _options| ApiToken.authenticate(token, oauth: true) }
      return if Current.api_token

      # Points apps at the OAuth metadata, so they can have the person sign in and approve them (RFC 9728).
      headers["WWW-Authenticate"] = %(Bearer realm="Goldcrest", resource_metadata="#{request.base_url}/.well-known/oauth-protected-resource/mcp")
      render_error nil, -32_001, "Sign in to connect, or send a valid API token as a Bearer token.", :unauthorized
    end

    # MCP asks servers to check Origin, so a web page in someone's browser can't talk to the server through them.
    # Clients that aren't browsers send none.
    def check_origin
      origin = request.headers["Origin"]
      return if origin.blank? || URI.parse(origin).host == request.host

      render_error nil, -32_002, "Requests from web pages on other sites aren't allowed.", :forbidden
    rescue URI::InvalidURIError
      render_error nil, -32_002, "Requests from web pages on other sites aren't allowed.", :forbidden
    end

    # After initializing, clients name the protocol version they agreed on. One this server doesn't know is turned away.
    def check_protocol_version
      version = request.headers["MCP-Protocol-Version"]
      return if version.blank? || version.in?(Mcp::Server::PROTOCOL_VERSIONS)

      render_error nil, Mcp::Server::INVALID_REQUEST, "Unsupported MCP-Protocol-Version: #{version.truncate(40)}", :bad_request
    end

    def parse_message
      if request.content_length.to_i > MAX_BODY || request.raw_post.to_s.bytesize > MAX_BODY
        render_error nil, Mcp::Server::INVALID_REQUEST, "The message is too long.", :content_too_large
      else
        JSON.parse(request.raw_post.to_s)
      end
    rescue JSON::ParserError
      render_error nil, Mcp::Server::PARSE_ERROR, "The body isn't JSON.", :bad_request
    end

    def render_error(id, code, message, status)
      render json: Mcp::Server.error_response(id, code, message), status:
    end
end
