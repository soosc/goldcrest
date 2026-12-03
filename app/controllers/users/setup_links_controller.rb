# A fresh link for someone to choose a password: a new invitation, or a reset for someone who forgot theirs. The server
# doesn't send email, so the admin passes the link on.
class Users::SetupLinksController < ApplicationController
  include AdminOnly

  rate_limit to: 30, within: 1.hour, only: :create, with: -> { redirect_to users_path, alert: "Try again later." }

  def create
    @user = User.find(params.expect(:user_id))

    if @user == Current.user
      redirect_to users_path, alert: "Change your own password from a link another admin makes.", status: :see_other
    else
      @link = invitation_url(@user.generate_token_for(:password_setup))
      render "users/link", status: :created
    end
  end
end
