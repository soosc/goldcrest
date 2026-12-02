class ApiTokensController < ApplicationController
  rate_limit to: 10, within: 1.hour, only: :create, with: -> { redirect_to api_tokens_path, alert: "Try again later." }

  def index
    @api_tokens = Current.user.api_tokens.order(created_at: :desc)
    @api_token = Current.user.api_tokens.new
  end

  # Shows the new token on this response only. It never goes in the flash, a redirect or a log.
  def create
    @api_token = Current.user.api_tokens.new(params.expect(api_token: [ :name ]))
    @api_tokens = Current.user.api_tokens.order(created_at: :desc)

    if @api_token.save
      render :created, status: :created
    else
      render :index, status: :unprocessable_content
    end
  end

  def destroy
    api_token = Current.user.api_tokens.find(params.expect(:id))
    api_token.destroy!
    redirect_to api_tokens_path, notice: "Revoked #{api_token.name}. Anything using it can no longer connect.", status: :see_other
  end
end
