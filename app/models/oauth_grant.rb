# A person's approval of one app, shown on the API tokens page as a connected app. The app holds a refresh token, which
# turns over each time it's used, and gets access tokens that last an hour. Access tokens are API tokens that only the
# MCP server takes. Disconnecting the app deletes them all.
class OauthGrant < ApplicationRecord
  SCOPE = "meetings:read".freeze
  ACCESS_TOKEN_LIFETIME = 1.hour
  REFRESH_TOKEN_LIFETIME = 90.days
  MAX_PER_USER = 25
  REFRESH_PREFIX = "goldcrest_refresh_".freeze

  belongs_to :user
  belongs_to :oauth_client

  has_many :api_tokens, dependent: :delete_all

  attr_reader :refresh_token

  validate :under_grant_limit, on: :create

  # The app's grant for the person who approved the code, made or renewed. Returns its new tokens.
  def self.start(authorization)
    attempts = 0
    begin
      find_or_initialize_by(user: authorization.user, oauth_client: authorization.oauth_client).issue_tokens
    rescue ActiveRecord::RecordNotUnique
      # Another request made the grant first: renew that one.
      retry if (attempts += 1) == 1
      raise
    end
  end

  # New tokens for the grant whose current refresh token this is, if it hasn't run out and the app is the one it was
  # issued to. The grant is locked, so two refreshes at once can't both turn the token over.
  def self.refresh(refresh_token, client:)
    return if refresh_token.blank?

    transaction do
      grant = lock.find_by(refresh_token_digest: digest(refresh_token), oauth_client: client, refresh_token_expires_at: Time.current..)
      grant&.issue_tokens
    end
  end

  # Whether the person can approve this app: they're under the limit, or it's one they approved before.
  def self.room_for?(user, client)
    user.oauth_grants.count < MAX_PER_USER || user.oauth_grants.exists?(oauth_client: client)
  end

  def self.digest(token)
    OpenSSL::Digest::SHA256.hexdigest(token)
  end

  # A new refresh token, replacing the last, and a new access token, as the token endpoint returns them. Access tokens
  # issued earlier keep working until they run out, so requests already on their way don't fail.
  def issue_tokens
    transaction do
      @refresh_token = REFRESH_PREFIX + SecureRandom.base58(40)
      update!(refresh_token_digest: self.class.digest(@refresh_token), refresh_token_expires_at: REFRESH_TOKEN_LIFETIME.from_now)
      api_tokens.where(expires_at: ...Time.current).delete_all # rubocop:disable Rails/SkipsModelValidations
      access = api_tokens.create!(user:, name: oauth_client.name, expires_at: ACCESS_TOKEN_LIFETIME.from_now)
      { access_token: access.plaintext, token_type: "Bearer", expires_in: ACCESS_TOKEN_LIFETIME.to_i, refresh_token: @refresh_token, scope: SCOPE }
    end
  end

  private
    # Locks the owner's row so two approvals at once can't both squeeze in under the limit.
    def under_grant_limit
      return unless user

      User.where(id: user_id).lock.pick(:id)
      errors.add(:base, "You have #{MAX_PER_USER} connected apps already. Disconnect one you don't use first.") if user.oauth_grants.count >= MAX_PER_USER
    end
end
