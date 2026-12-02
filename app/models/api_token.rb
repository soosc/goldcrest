# Lets a machine client, such as the desktop recorder, act for its user. Only a digest is stored; the token itself is
# shown once, when it's made.
class ApiToken < ApplicationRecord
  PREFIX = "goldcrest_".freeze
  MAX_PER_USER = 25
  LAST_USED_RESOLUTION = 1.minute

  belongs_to :user

  attr_reader :plaintext

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 100 }
  validate :under_token_limit, on: :create

  before_validation :generate_token, on: :create

  def self.authenticate(plaintext)
    return if plaintext.blank?

    find_by(token_digest: digest(plaintext))&.tap(&:record_use)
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
      return unless user

      User.where(id: user_id).lock.pick(:id)
      errors.add(:base, "You have #{MAX_PER_USER} API tokens already. Revoke one you don't use first.") if user.api_tokens.count >= MAX_PER_USER
    end
end
