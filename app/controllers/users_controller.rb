# The admin's list of everyone on the server: add people, change who's an admin, and remove people.
class UsersController < ApplicationController
  include AdminOnly

  rate_limit to: 30, within: 1.hour, only: :create, with: -> { redirect_to users_path, alert: "That's a lot of invitations. Try again later." }

  before_action :set_user, only: %i[ update destroy ]
  before_action :refuse_yourself, only: %i[ update destroy ]

  def index
    @users = User.by_email_address
    @user = User.new
  end

  # Shows the new person's setup link on this response only, like an API token: it never goes in the flash or a log.
  def create
    @user = User.invite(params.expect(user: [ :email_address ])[:email_address])

    if @user.persisted?
      @link = invitation_url(@user.generate_token_for(:password_setup))
      render "users/link", status: :created
    else
      @users = User.by_email_address
      render :index, status: :unprocessable_content
    end
  end

  def update
    admin = ActiveModel::Type::Boolean.new.cast(params.expect(user: [ :admin ])[:admin])

    if @user.change_role(admin:)
      redirect_to users_path, notice: "#{@user.email_address} is #{admin ? "an admin" : "no longer an admin"}.", status: :see_other
    else
      redirect_to users_path, alert: @user.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def destroy
    if @user.remove
      redirect_to users_path, notice: "Removed #{@user.email_address} and their meetings.", status: :see_other
    else
      redirect_to users_path, alert: @user.errors.full_messages.to_sentence, status: :see_other
    end
  end

  private
    def set_user
      @user = User.find(params.expect(:id))
    end

    # An admin who demoted or removed themselves would lose this page mid-click; another admin can do it.
    def refuse_yourself
      redirect_to users_path, alert: "Ask another admin to change or remove your own account.", status: :see_other if @user == Current.user
    end
end
