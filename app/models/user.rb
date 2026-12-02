class User < ApplicationRecord
  EMAIL_LENGTH = 254
  PASSWORD_LENGTH = 12..72

  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :api_tokens, dependent: :destroy
  has_many :recordings, dependent: :destroy

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address, presence: true, length: { maximum: EMAIL_LENGTH },
    format: { with: URI::MailTo::EMAIL_REGEXP, message: "must be an email address" }
  validates :password, length: { in: PASSWORD_LENGTH }, allow_nil: true

  # Makes the server's first account. The table lock means two people setting up at once can't both get one; once an
  # account exists this returns a user carrying an error instead.
  def self.create_first(attributes)
    transaction do
      connection.execute("LOCK TABLE users IN SHARE ROW EXCLUSIVE MODE")
      user = new(attributes)
      if exists?
        user.errors.add(:base, "This server already has an account. Sign in instead.")
      elsif user.valid?
        user.save!
      end
      user
    end
  end
end
