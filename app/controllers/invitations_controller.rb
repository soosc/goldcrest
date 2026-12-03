# Where a setup link lands: the person chooses a password, which joins them to the server or resets a forgotten one,
# and signs them in.
class InvitationsController < ApplicationController
  allow_unauthenticated_access
  rate_limit to: 10, within: 3.minutes, only: :update, with: -> { redirect_to new_session_path, alert: "Try again later." }

  before_action :set_user_by_token

  def show
  end

  def update
    choice = params.expect(user: %i[ password password_confirmation ])
    if @user.choose_password(password: choice[:password], password_confirmation: choice[:password_confirmation])
      start_new_session_for @user
      redirect_to root_path, notice: "You're signed in. Make an API token to connect the desktop app."
    else
      render :show, status: :unprocessable_content
    end
  end

  private
    def set_user_by_token
      @user = User.find_by_token_for(:password_setup, params[:token])
      redirect_to new_session_path, alert: "That link has expired or been used. Ask an admin for a new one." unless @user
    end
end
