# Where the desktop app starts signing in, before it has a token: it gets a device code to keep, a user code to show,
# and the page to open in the browser.
class Api::V1::DeviceAuthorizationsController < Api::V1::BaseController
  skip_before_action :authenticate

  rate_limit to: 10, within: 10.minutes, only: :create, name: "device-authorizations",
    with: -> { render_error "Too many sign-in attempts. Try again later.", :too_many_requests }

  def create
    @authorization = DeviceAuthorization.start(client_name: params[:client_name].to_s)
    render :create, status: :created
  end
end
