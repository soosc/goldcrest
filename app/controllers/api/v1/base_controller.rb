# The JSON API the desktop app uses. Every request carries an API token in an `Authorization: Bearer` header.
class Api::V1::BaseController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  rate_limit to: 120, within: 1.minute, with: -> { render_error "Too many requests. Slow down and try again.", :too_many_requests }

  before_action :authenticate

  rescue_from ActiveRecord::RecordNotFound, with: -> { render_error "Not found.", :not_found }
  rescue_from ActionController::ParameterMissing, with: ->(error) { render_error error.message, :bad_request }

  private
    def authenticate
      Current.api_token = authenticate_with_http_token { |token, _options| ApiToken.authenticate(token) }
      return if Current.api_token

      headers["WWW-Authenticate"] = 'Bearer realm="Goldcrest"'
      render_error "Send a valid API token as a Bearer token.", :unauthorized
    end

    def render_error(message, status, details: nil)
      render json: { error: message, details: details }.compact, status:
    end
end
