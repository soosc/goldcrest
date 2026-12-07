class OidcSessionsController < ApplicationController
  # The middleware verifies the OpenID Connect response before passing its identity to this callback.
  allow_unauthenticated_access only: %i[ create failure ]
  rate_limit to: 20, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Try again later." }

  def create
    identity = request.env["omniauth.auth"]
    issuer = Rails.configuration.x.oidc_issuer
    return failure unless verified_identity?(identity, issuer)

    destination = after_authentication_url
    signed_in = User.transaction do
      user = User.lock.find_by(oidc_issuer: issuer, oidc_subject: identity["uid"])
      if user
        user.update!(joined_at: Time.current) unless user.joined?
        terminate_session if resume_session
        reset_session
        start_new_session_for(user)
      end
    end

    if signed_in
      redirect_to destination, status: :see_other
    else
      redirect_to new_session_path, alert: "This organization identity isn’t linked to an account. Contact your Goldcrest admin."
    end
  end

  def failure
    if params[:strategy] == "google" && authenticated?
      redirect_to google_calendar_path, alert: "Connecting Google Calendar didn’t finish. Try again."
    else
      redirect_to new_session_path, alert: "Organization sign-in didn’t finish. Try again or sign in with your password."
    end
  end

  private
    def verified_identity?(identity, issuer)
      issuer.present? && identity&.fetch("provider", nil) == "organization" &&
        identity.dig("extra", "raw_info", "iss") == issuer && identity.dig("credentials", "id_token").present? &&
        identity["uid"].present?
    end
end
