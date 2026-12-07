# The token endpoint: an app trades its authorization code, or its refresh token, for an access token and a new
# refresh token.
class Oauth::TokensController < Oauth::ApiController
  rate_limit to: 60, within: 1.minute, with: -> { render_oauth_error "invalid_request", "Too many requests. Slow down and try again.", status: :too_many_requests }

  before_action :set_client, :check_resource

  def create
    tokens = case params[:grant_type]
    when "authorization_code" then exchange_code
    when "refresh_token" then OauthGrant.refresh(params[:refresh_token].to_s, client: @client)
    else return render_oauth_error("unsupported_grant_type", "Use authorization_code or refresh_token.")
    end

    if tokens
      no_store
      render json: tokens
    else
      render_oauth_error "invalid_grant", "The code or refresh token is wrong, has expired or was already used. Connect the app again."
    end
  rescue ActiveRecord::RecordInvalid => error
    render_oauth_error "invalid_grant", error.record.errors.full_messages.to_sentence
  end

  private
    def set_client
      @client = client
      render_oauth_error "invalid_client", "Register the app first, and send its client_id.", status: :unauthorized unless @client
    end

    # Tokens are only for the MCP endpoint, so an app asking for them for anywhere else is turned away (RFC 8707).
    def check_resource
      return if params[:resource].blank? || resources.include?(params[:resource].to_s.chomp("/"))

      render_oauth_error "invalid_target", "This server's only resource is its MCP endpoint."
    end

    def exchange_code
      authorization = OauthAuthorizationCode.redeem(code: params[:code], client: @client, redirect_uri: params[:redirect_uri], code_verifier: params[:code_verifier])
      OauthGrant.start(authorization) if authorization
    end
end
