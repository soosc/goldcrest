# Someone who can sign in. The server's first account is its admin; admins add everyone else, who each see only their
# own meetings.
class User < ApplicationRecord
  EMAIL_LENGTH = 254
  PASSWORD_LENGTH = 12..72
  MAX_USERS = 1_000
  SETUP_LINK_LIFETIME = 7.days
  OIDC_SUBJECT_LENGTH = 255

  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :api_tokens, dependent: :destroy
  has_many :oauth_grants, dependent: :destroy
  has_many :oauth_authorization_codes, dependent: :delete_all
  has_many :device_authorizations, dependent: :destroy
  has_many :recordings, dependent: :destroy
  has_many :note_templates, dependent: :destroy
  has_one :google_calendar_connection, dependent: :destroy

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address, presence: true, length: { maximum: EMAIL_LENGTH }, uniqueness: true,
    format: { with: URI::MailTo::EMAIL_REGEXP, message: "must be an email address" }
  validates :password, length: { in: PASSWORD_LENGTH }, allow_nil: true
  validates :oidc_subject, allow_nil: true, uniqueness: { scope: :oidc_issuer },
    length: { maximum: OIDC_SUBJECT_LENGTH }, format: { with: /\A[\x21-\x7e]+\z/ }
  validates :oidc_issuer, presence: true, length: { maximum: 2048 }, if: :oidc_subject?
  validate :default_template_is_usable, if: -> { default_template_key.present? && will_save_change_to_default_template_key? }

  # A link to choose a password: an invitation for someone who hasn't joined yet, or a reset for someone who has.
  # Choosing a password changes its salt, which retires the link.
  generates_token_for :password_setup, expires_in: SETUP_LINK_LIFETIME do
    password_salt.last(10)
  end

  scope :admins, -> { where(admin: true) }
  scope :by_email_address, -> { order(:email_address) }

  # Runs the block with the users table locked against writes, for changes that depend on counting accounts: making
  # the first one, staying under the cap, and never losing the last admin.
  def self.exclusively(&)
    transaction do
      connection.execute("LOCK TABLE users IN SHARE ROW EXCLUSIVE MODE")
      yield
    end
  end

  # Makes the server's first account, its admin. Once an account exists this returns a user carrying an error instead.
  def self.create_first(attributes)
    exclusively do
      user = new(attributes.merge(admin: true, joined_at: Time.current))
      if exists?
        user.errors.add(:base, "This server already has an account. Sign in instead.")
      elsif user.valid?
        user.save!
      end
      user
    end
  end

  # Adds someone to the server. Their password is random until they choose one from a setup link.
  def self.invite(email_address)
    exclusively do
      user = new(email_address:, password: SecureRandom.base58(40))
      if count >= MAX_USERS
        user.errors.add(:base, "This server has #{MAX_USERS} people already. Remove someone first.")
      elsif user.valid?
        user.save!
      end
      user
    end
  end

  # The template new recordings use unless they ask for another, if it still exists.
  def default_template
    NoteTemplate.for(self, default_template_key) if default_template_key.present?
  end

  def joined?
    joined_at.present?
  end

  # Retire prior sessions and desktop credentials when the identity they may belong to changes.
  def set_oidc_identity(issuer:, subject:)
    with_lock do
      was_linked = oidc_subject?
      assign_attributes(oidc_issuer: issuer, oidc_subject: subject)
      changed = will_save_change_to_oidc_subject? || will_save_change_to_oidc_issuer?
      saved = save
      if saved && changed && was_linked
        sessions.destroy_all
        api_tokens.destroy_all
        oauth_grants.destroy_all
        oauth_authorization_codes.destroy_all
        device_authorizations.destroy_all
      end
      saved
    end
  rescue ActiveRecord::RecordNotUnique
    errors.add(:oidc_subject, :taken)
    false
  end

  # Sets the password from a setup link, joining the server the first time, and signs out everywhere else.
  def choose_password(password:, password_confirmation:)
    transaction do
      saved = update(password:, password_confirmation:, joined_at: joined_at || Time.current)
      sessions.destroy_all if saved
      saved
    end
  end

  def change_role(admin:)
    self.class.exclusively do
      if !admin && last_admin?
        errors.add(:base, "#{email_address} is the only admin. Make someone else an admin first.")
        false
      else
        update!(admin:)
      end
    end
  end

  # Removes the account and everything in it.
  def remove
    self.class.exclusively do
      if last_admin?
        errors.add(:base, "#{email_address} is the only admin. Make someone else an admin first.")
        false
      else
        destroy!
      end
    end
  end

  private
    def default_template_is_usable
      errors.add(:default_template_key, "isn't a template you can use") unless default_template
    end

    def last_admin?
      admin? && self.class.admins.where.not(id:).none?
    end
end
