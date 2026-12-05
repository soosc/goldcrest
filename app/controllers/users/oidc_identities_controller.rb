class Users::OidcIdentitiesController < ApplicationController
  include AdminOnly

  before_action :set_user

  def edit
  end

  def update
    subject = params.expect(user: [ :oidc_subject ]).fetch(:oidc_subject, "").strip.presence
    issuer = Rails.configuration.x.oidc_issuer if subject
    if @user.set_oidc_identity(issuer:, subject:)
      redirect_to users_path, notice: "Organization sign-in updated.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  private
    def set_user
      raise ActiveRecord::RecordNotFound if Rails.configuration.x.oidc_issuer.blank?

      @user = User.find(params.expect(:user_id))
    end
end
