# Makes the server's first account. Once one exists this page only points people to sign in.
class SetupsController < ApplicationController
  # Nobody can sign in before the first account exists, and require_no_users closes both actions once it does.
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_setup_path, alert: "Try again later." }

  before_action :require_no_users

  def new
    @user = User.new
  end

  def create
    @user = User.create_first(params.expect(user: %i[ email_address password password_confirmation ]))

    if @user.persisted?
      start_new_session_for @user
      redirect_to root_path, notice: "Your account is ready. Make an API token to connect the desktop app."
    else
      render :new, status: :unprocessable_content
    end
  end

  private
    def require_no_users
      redirect_to new_session_path, notice: "This server already has an account. Sign in." if User.exists?
    end
end
