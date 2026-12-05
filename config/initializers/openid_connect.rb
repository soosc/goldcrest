issuer = ENV["OIDC_ISSUER"].presence
identifier = ENV["OIDC_CLIENT_ID"].presence
secret = ENV["OIDC_CLIENT_SECRET"].presence
callback = ENV["OIDC_CALLBACK_URL"].presence
settings = [ issuer, identifier, secret, callback ]

if settings.any?
  raise ArgumentError, "Set all four OIDC environment variables to enable single sign-on." unless settings.all?

  issuer_url, callback_url = [ issuer, callback ].map { |value| URI.parse(value) }
  unless [ issuer_url, callback_url ].all? { |url| url.is_a?(URI::HTTPS) && url.host.present? && !url.userinfo && !url.query && !url.fragment }
    raise ArgumentError, "Use HTTPS URLs without credentials, queries or fragments for OIDC."
  end

  Rails.application.config.x.oidc_issuer = issuer
  origin = callback_url.dup
  origin.path = ""
  OmniAuth.config.full_host = origin.to_s
  # OmniAuth validates the Rails form token before starting the redirect flow.
  OmniAuth.config.request_validation_phase = OmniAuth::AuthenticityTokenProtection.new(key: :_csrf_token)
  Rails.application.config.middleware.use OmniAuth::Builder do
    provider :openid_connect, name: "organization",
      issuer: issuer, discovery: true, scope: [ :openid ], pkce: true, client_signing_alg: :RS256,
      client_options: { identifier: identifier, secret: secret, redirect_uri: callback }
  end
end
