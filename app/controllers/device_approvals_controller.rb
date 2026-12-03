# The page the desktop app opens in the browser. The person signs in, checks that the code matches the one the app
# shows, and approves or turns down the app.
class DeviceApprovalsController < ApplicationController
  # Codes are short enough to type, so guessing them has to be slow: someone approving another person's code would
  # connect that person's app to their own account.
  rate_limit to: 30, within: 10.minutes, with: -> { render plain: "Too many tries. Wait a few minutes and try again.", status: :too_many_requests }

  before_action :set_authorization, only: %i[ create destroy ]

  def show
    @authorization = DeviceAuthorization.for_user_code(params[:code])
    flash.now[:alert] = "That code has expired or doesn't exist. Start signing in again from the desktop app." if params[:code].present? && @authorization&.state != :pending
  end

  def create
    if @authorization.approve(Current.user)
      redirect_to device_approval_path, notice: "#{@authorization.client_name} is connected to your account. You can go back to it now."
    else
      redirect_to device_approval_path, alert: "That code has expired. Start signing in again from the desktop app."
    end
  end

  def destroy
    @authorization.deny
    redirect_to device_approval_path, notice: "Turned down. That app can't connect to your account.", status: :see_other
  end

  private
    def set_authorization
      @authorization = DeviceAuthorization.for_user_code(params.expect(:code))
      redirect_to device_approval_path, alert: "That code doesn't exist. Check it against the desktop app." unless @authorization
    end
end
