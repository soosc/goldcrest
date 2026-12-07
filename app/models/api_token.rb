# Lets a machine client, such as the desktop recorder, act for its user. Only a digest is stored; the token itself is
# shown once, when it's made. Tokens that belong to an OAuth grant are an app's access tokens: they expire, and only
# the MCP server takes them.
class ApiToken < ApplicationRecord
  PREFIX = "goldcrest_".freeze
  MAX_PER_USER = 25
  LAST_USED_RESOLUTION = 1.minute

  belongs_to :user
  belongs_to :oauth_grant, optional: true

  # The tokens people make themselves on the API tokens page.
  scope :personal, -> { where(oauth_grant_id: nil) }

  attr_reader :plaintext

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 100 }
  validate :under_token_limit, on: :create

  before_validation :generate_token, on: :create

  # The token, unless it has expired. OAuth access tokens are only found when oauth is true.
  def self.authenticate(plaintext, oauth: false)
    return if plaintext.blank?

    tokens = oauth ? all : personal
    tokens.where(expires_at: nil).or(tokens.where(expires_at: Time.current..)).find_by(token_digest: digest(plaintext))&.tap(&:record_use)
  end

  def self.digest(plaintext)
    OpenSSL::Digest::SHA256.hexdigest(plaintext)
  end

  # A usage timestamp isn't a change to the token, so it runs no callbacks and leaves updated_at alone.
  def record_use
    update_column(:last_used_at, Time.current) if last_used_at.nil? || last_used_at < LAST_USED_RESOLUTION.ago # rubocop:disable Rails/SkipsModelValidations
  end

  private
    def generate_token
      @plaintext = PREFIX + SecureRandom.base58(40)
      self.token_digest = self.class.digest(@plaintext)
    end

    # Locks the owner's row so two creates at once can't both squeeze in under the limit.
    def under_token_limit
      return unless user && oauth_grant_id.nil?

      User.where(id: user_id).lock.pick(:id)
      errors.add(:base, "You have #{MAX_PER_USER} API tokens already. Revoke one you don't use first.") if user.api_tokens.personal.count >= MAX_PER_USER
    end
end
