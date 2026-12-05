# An app that connects to the MCP server through OAuth, such as Claude or ChatGPT. Apps register themselves (dynamic
# client registration, RFC 7591), so a client proves nothing about who made it: a person approves each one, on a page
# that shows where it will send them.
class OauthClient < ApplicationRecord
  NAME_LENGTH = 100
  MAX_REDIRECT_URIS = 10
  REDIRECT_URI_LENGTH = 2_000
  # Registrations nobody approved within this long are deleted.
  UNUSED_LIFETIME = 1.day
  LOOPBACK_HOSTS = %w[ localhost 127.0.0.1 [::1] ].freeze
  # Schemes that run or read something in the browser instead of taking it to an app.
  UNSAFE_SCHEMES = %w[ javascript data file vbscript blob about filesystem view-source ].freeze

  has_many :grants, class_name: "OauthGrant", dependent: :destroy
  has_many :authorization_codes, class_name: "OauthAuthorizationCode", dependent: :delete_all

  # Apps name themselves, so the name is cut to fit rather than refused.
  normalizes :name, with: ->(name) { name.squish.truncate(NAME_LENGTH) }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validate :redirect_uris_are_safe

  before_validation :generate_client_id, on: :create

  # Clears out registrations nobody approved. Called before each registration, so they can't pile up.
  def self.prune_unused
    stale = where(created_at: ...UNUSED_LIFETIME.ago).where.missing(:grants).limit(1_000).ids
    # Unapproved apps have nothing anyone needs, so they go in two statements without loading them.
    OauthAuthorizationCode.where(oauth_client_id: stale).delete_all # rubocop:disable Rails/SkipsModelValidations
    where(id: stale).delete_all # rubocop:disable Rails/SkipsModelValidations
  end

  def self.safe_redirect_uri?(value)
    uri = URI.parse(value.to_s)
    value.to_s.length <= REDIRECT_URI_LENGTH && uri.fragment.nil? && uri.userinfo.nil? && safe_scheme?(uri)
  rescue URI::InvalidURIError
    false
  end

  def self.safe_scheme?(uri)
    case uri.scheme&.downcase
    when "https" then uri.host.present?
    when "http" then LOOPBACK_HOSTS.include?(uri.host)
    when nil, *UNSAFE_SCHEMES then false
    else true # An app's own scheme, like cursor://
    end
  end

  # Whether this app registered the address. Apps on the person's own computer listen on whatever port is free, so
  # loopback addresses match on any port (RFC 8252).
  def redirect_uri?(value)
    redirect_uris.include?(value) || redirect_uris.any? { same_loopback_address?(it, value) }
  end

  # Where the app sends people back to, for the approval page: the site, or the app for an app's own scheme.
  def redirect_destination(redirect_uri)
    uri = URI.parse(redirect_uri)
    uri.scheme.in?(%w[ http https ]) ? uri.host : "the #{uri.scheme} app"
  end

  private
    def same_loopback_address?(registered, requested)
      registered, requested = URI.parse(registered), URI.parse(requested.to_s)
      requested.scheme == "http" && LOOPBACK_HOSTS.include?(requested.host) &&
        [ registered.scheme, registered.host, registered.path, registered.query ] == [ requested.scheme, requested.host, requested.path, requested.query ]
    rescue URI::InvalidURIError
      false
    end

    def generate_client_id
      self.client_id = "goldcrest_client_#{SecureRandom.base58(24)}"
    end

    def redirect_uris_are_safe
      uris = Array(redirect_uris)
      if uris.empty? || uris.size > MAX_REDIRECT_URIS
        errors.add(:redirect_uris, "must list between 1 and #{MAX_REDIRECT_URIS} addresses")
      elsif !uris.all? { it.is_a?(String) && self.class.safe_redirect_uri?(it) }
        errors.add(:redirect_uris, "must be https addresses, http addresses on this computer, or an app's own scheme, without fragments")
      end
    end
end
