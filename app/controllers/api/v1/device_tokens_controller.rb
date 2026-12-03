# Where the desktop app waits while someone approves it in the browser, then collects its API token, once.
class Api::V1::DeviceTokensController < Api::V1::BaseController
  skip_before_action :authenticate

  def create
    authorization = DeviceAuthorization.for_device_code(params[:device_code].to_s)
    return render_error("Start signing in again.", :not_found) unless authorization

    case authorization.state
    when :pending then render json: { status: "pending", interval: DeviceAuthorization::POLL_INTERVAL.to_i }, status: :accepted
    when :approved then render_token(authorization)
    when :denied then render_error "The sign-in was turned down in the browser.", :forbidden
    else render_error "This sign-in has expired or was already used. Start signing in again.", :gone
    end
  end

  private
    def render_token(authorization)
      api_token = authorization.redeem
      if api_token&.persisted?
        render json: { api_token: api_token.plaintext, email_address: api_token.user.email_address }, status: :created
      elsif api_token
        render_error "Your account couldn't get another API token.", :conflict, details: api_token.errors.full_messages
      else
        render_error "This sign-in has expired or was already used. Start signing in again.", :gone
      end
    end
end
