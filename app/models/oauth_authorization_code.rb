# What a person's approval sends back to an app: a code it trades for tokens once, within a few minutes, proving with
# its PKCE verifier (RFC 7636) that it's the app that asked.
class OauthAuthorizationCode < ApplicationRecord
  LIFETIME = 5.minutes
  # PKCE's verifiers and S256 challenges are 43 to 128 unreserved characters.
  PKCE_FORMAT = /\A[A-Za-z0-9\-._~]{43,128}\z/

  belongs_to :user
  belongs_to :oauth_client

  attr_reader :code

  validates :code_challenge, format: { with: PKCE_FORMAT }
  validates :redirect_uri, presence: true, length: { maximum: OauthClient::REDIRECT_URI_LENGTH }

  before_validation :generate_code, on: :create

  # Issues a code, and clears out codes that ran out.
  def self.issue(**attributes)
    where(expires_at: ...Time.current).delete_all # rubocop:disable Rails/SkipsModelValidations
    create!(**attributes)
  end

  # The code's record, if it's unexpired, for this client and redirect address, and the verifier matches. A code is
  # used up when it's presented, right or wrong, so it can't be tried twice.
  def self.redeem(code:, client:, redirect_uri:, code_verifier:)
    record = transaction { lock.find_by(code_digest: digest(code.to_s))&.tap(&:destroy!) } if code.present?
    record if record&.redeemable?(client:, redirect_uri:, code_verifier:)
  end

  def self.digest(code)
    OpenSSL::Digest::SHA256.hexdigest(code)
  end

  # OAuth 2.1 leaves redirect_uri out of the token request, since PKCE binds the code to the app. When it's sent, it
  # must match.
  def redeemable?(client:, redirect_uri:, code_verifier:)
    expires_at.future? && oauth_client == client && (redirect_uri.blank? || redirect_uri == self.redirect_uri) &&
      code_verifier.to_s.match?(PKCE_FORMAT) &&
      ActiveSupport::SecurityUtils.secure_compare(Base64.urlsafe_encode64(OpenSSL::Digest::SHA256.digest(code_verifier), padding: false), code_challenge)
  end

  private
    def generate_code
      @code = SecureRandom.base58(40)
      self.code_digest = self.class.digest(@code)
      self.expires_at = LIFETIME.from_now
    end
end
