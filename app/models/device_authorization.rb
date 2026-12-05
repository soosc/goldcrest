# Lets the desktop app connect to someone's account without them pasting a token, following OAuth's device
# authorization grant (RFC 8628). The app gets a device code it keeps to itself and a short user code it shows, and
# opens this server in the browser. The person signs in, checks the codes match and approves, and the app trades its
# device code for an API token, once.
class DeviceAuthorization < ApplicationRecord
  LIFETIME = 10.minutes
  POLL_INTERVAL = 5.seconds
  # No vowels, so a code never spells a word, and no letters that look like digits.
  USER_CODE_ALPHABET = "BCDFGHJKLMNPQRSTVWXZ".chars.freeze
  USER_CODE_LENGTH = 8
  DEFAULT_CLIENT_NAME = "Goldcrest desktop app".freeze

  belongs_to :user, optional: true

  attr_reader :device_code

  # The app names itself, so its name is cut to fit rather than refused.
  normalizes :client_name, with: ->(name) { name.squish.truncate(100) }

  validates :client_name, presence: true, length: { maximum: 100 }

  before_validation :generate_codes, on: :create

  # Starts a request for a desktop app, and clears out ones that ended long ago.
  def self.start(client_name:)
    # Old requests have nothing anyone needs and no callbacks, so they're deleted in one statement without loading them.
    where(expires_at: ...1.day.ago).delete_all # rubocop:disable Rails/SkipsModelValidations
    begin
      create!(client_name: client_name.presence || DEFAULT_CLIENT_NAME)
    rescue ActiveRecord::RecordNotUnique
      # Two requests drew the same user code, a one-in-billions chance: draw again.
      retry
    end
  end

  def self.for_device_code(device_code)
    find_by(device_code_digest: digest(device_code)) if device_code.present?
  end

  # Takes a user code however it was typed: any case, with or without the dash.
  def self.for_user_code(user_code)
    find_by(user_code: user_code.to_s.upcase.delete("^A-Z")) if user_code.present?
  end

  def self.digest(device_code)
    OpenSSL::Digest::SHA256.hexdigest(device_code)
  end

  def state
    if redeemed_at then :redeemed
    elsif denied_at then :denied
    elsif expires_at.past? then :expired
    elsif approved_at then :approved
    else :pending
    end
  end

  # How the code reads on screen, the way the desktop app shows it: BCDF-GHJK.
  def display_code
    user_code.scan(/.{4}/).join("-")
  end

  def approve(user)
    with_lock do
      state == :pending && update!(user:, approved_at: Time.current)
    end
  end

  def deny
    with_lock do
      state == :pending && update!(denied_at: Time.current)
    end
  end

  # Makes the approved account's API token, the first time it's asked for. Returns the token, which carries errors if
  # the account has as many as it may, or nil if this request can't give one.
  def redeem
    account = user
    return unless account

    # Identity changes revoke this request and its tokens under the account lock.
    account.with_lock do
      with_lock do
        next unless state == :approved && user_id == account.id

        api_token = account.api_tokens.new(name: client_name)
        update!(redeemed_at: Time.current) if api_token.save
        api_token
      end
    end
  rescue ActiveRecord::RecordNotFound
    nil
  end

  private
    def generate_codes
      @device_code = SecureRandom.base58(43)
      self.device_code_digest = self.class.digest(@device_code)
      self.user_code = Array.new(USER_CODE_LENGTH) { USER_CODE_ALPHABET.sample(random: SecureRandom) }.join
      self.expires_at = LIFETIME.from_now
    end
end
