class ApiTokensController < ApplicationController
  rate_limit to: 10, within: 1.hour, only: :create, with: -> { redirect_to api_tokens_path, alert: "Try again later." }

  before_action :set_lists, only: %i[ index create ]

  def index
    @api_token = Current.user.api_tokens.new
  end

  # Shows the new token on this response only. It never goes in the flash, a redirect or a log.
  def create
    @api_token = Current.user.api_tokens.new(params.expect(api_token: [ :name ]))

    if @api_token.save
      render :created, status: :created
    else
      render :index, status: :unprocessable_content
    end
  end

  def destroy
    api_token = Current.user.api_tokens.personal.find(params.expect(:id))
    api_token.destroy!
    redirect_to api_tokens_path, notice: "Revoked #{api_token.name}. Anything using it can no longer connect.", status: :see_other
  end

  private
    # The tokens people made here, and the apps they approved through OAuth, which hold tokens of their own.
    def set_lists
      @api_tokens = Current.user.api_tokens.personal.order(created_at: :desc)
      @connected_apps = Current.user.oauth_grants.includes(:oauth_client).order(created_at: :desc)
    end
end
