# An app that connects to the MCP server through OAuth, such as Claude or ChatGPT. Its client_id is either the address
# of a metadata document it publishes, which is read again as it goes stale, or one it was given when it registered
# itself (dynamic client registration, RFC 7591). Anyone can do either, so a person approves each app, on a page that
# shows where it will send them.
class OauthClient < ApplicationRecord
  NAME_LENGTH = 100
  MAX_REDIRECT_URIS = 10
  REDIRECT_URI_LENGTH = 2_000
  # Apps nobody approved within this long are deleted.
  UNUSED_LIFETIME = 1.day
  LOOPBACK_HOSTS = %w[ localhost 127.0.0.1 [::1] ].freeze
  # Schemes that run or read something in the browser instead of taking it to an app.
  UNSAFE_SCHEMES = %w[ javascript data file vbscript blob about filesystem view-source ].freeze

  has_many :grants, class_name: "OauthGrant", dependent: :destroy
  has_many :authorization_codes, class_name: "OauthAuthorizationCode", dependent: :delete_all

  # Apps name themselves, so the name is cut to fit rather than refused. Postgres can't store a null character.
  normalizes :name, with: ->(name) { name.delete("\u0000").squish.truncate(NAME_LENGTH) }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validate :redirect_uris_are_safe

  before_validation :generate_client_id, on: :create

  # The app asking to connect. One whose client_id is an address is read from there, unless it was read recently. Raises
  # OauthClientMetadata::Error when it can't be. This can make a web request, so only signed-in people's requests may
  # call it: endpoints apps call look up the client_id instead.
  def self.identify(client_id)
    return find_by(client_id:) unless client_id.start_with?("https://")

    client = find_or_initialize_by(client_id:)
    client.refresh_metadata unless client.metadata_expires_at&.future?
    client
  rescue ActiveRecord::RecordNotUnique
    # Someone else connecting the same app saved it first.
    find_by(client_id:)
  end

  # Clears out apps nobody approved. Called before each one is added, so they can't pile up. Reading an app's metadata
  # again updates it, so one that's being approved now isn't cleared out.
  def self.prune_unused
    stale = where(updated_at: ...UNUSED_LIFETIME.ago).where.missing(:grants).limit(1_000).ids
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

  def refresh_metadata
    metadata = OauthClientMetadata.fetch(client_id)
    self.class.prune_unused if new_record?
    update!(name: metadata.name, redirect_uris: metadata.redirect_uris, metadata_expires_at: metadata.expires_at)
  rescue ActiveRecord::RecordInvalid
    raise OauthClientMetadata::Error, "The app’s details at #{publisher} can’t be used: #{errors.full_messages.to_sentence}."
  end

  # The site that vouches for the app's details, for an app that publishes them. Nobody vouches for one that registered.
  def publisher
    URI.parse(client_id).host if client_id.start_with?("https://")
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

  def self.loopback?(redirect_uri)
    LOOPBACK_HOSTS.include?(URI.parse(redirect_uri).host)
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
      self.client_id ||= "goldcrest_client_#{SecureRandom.base58(24)}"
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
