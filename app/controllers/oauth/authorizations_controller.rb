# The page where a person approves an app, such as Claude, to read their meetings through the MCP server. Signing in
# first, if they need to, brings them back here.
class Oauth::AuthorizationsController < ApplicationController
  # Opening the page can read the app's details from its site, so that's limited too.
  rate_limit to: 30, within: 1.minute, with: -> { redirect_to root_path, alert: "Try again later." }

  before_action :set_authorization

  def new
    @full = !OauthGrant.room_for?(Current.user, @authorization.client)
  end

  def create
    if !OauthGrant.room_for?(Current.user, @authorization.client)
      @full = true
      render :new, status: :unprocessable_content
    else
      redirect_to @authorization.redirect_url(**answer, iss: request.base_url), allow_other_host: true, status: :see_other
    end
  end

  private
    # What the app is told: a code to trade for tokens, or that the person said no.
    def answer
      if params[:decision] == "allow"
        { code: OauthAuthorizationCode.issue(user: Current.user, oauth_client: @authorization.client,
          code_challenge: @authorization.fields[:code_challenge], redirect_uri: @authorization.redirect_uri).code }
      else
        { error: "access_denied", error_description: "The person didn’t allow it." }
      end
    end

    # Problems are explained on this page, with a link back to the app when there's one to go back to. Anyone can
    # register an app, so sending people on to it before they've chosen to would make this an open redirect
    # (RFC 9700 §4.11.2).
    def set_authorization
      @authorization = OauthAuthorizationRequest.new(params.permit(*OauthAuthorizationRequest::FIELDS), resources: [ mcp_url, request.base_url ])
      if (reason = @authorization.unreturnable_reason)
        render :problem, status: :bad_request, locals: { reason:, back: nil }
      elsif (error, description = @authorization.error)
        back = @authorization.redirect_url(error:, error_description: description, iss: request.base_url)
        render :problem, status: :bad_request, locals: { reason: "The app’s request can’t be approved: #{description}", back: }
      end
    end
end
