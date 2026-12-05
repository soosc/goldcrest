# Token revocation (RFC 7009): an app that's disconnecting can end its own refresh or access token. The answer is the
# same whether or not the token was valid.
class Oauth::RevocationsController < Oauth::ApiController
  rate_limit to: 60, within: 1.minute, with: -> { render_oauth_error "invalid_request", "Too many requests. Slow down and try again.", status: :too_many_requests }

  def create
    app = client
    return render_oauth_error("invalid_client", "Send the app's client_id.", status: :unauthorized) unless app

    token = params[:token].to_s
    if token.start_with?(OauthGrant::REFRESH_PREFIX)
      app.grants.find_by(refresh_token_digest: OauthGrant.digest(token))&.destroy!
    elsif token.present?
      ApiToken.joins(:oauth_grant).where(oauth_grants: { oauth_client_id: app.id }).find_by(token_digest: ApiToken.digest(token))&.destroy!
    end
    head :ok
  end
end
