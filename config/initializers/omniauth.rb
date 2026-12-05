# Outside sign-in through OmniAuth: signing in with the organization's identity provider (SSO), and connecting Google
# Calendar. Each is on only when all of its environment variables are set.
oidc = %w[ OIDC_ISSUER OIDC_CLIENT_ID OIDC_CLIENT_SECRET OIDC_CALLBACK_URL ].map { ENV[it].presence }
google = %w[ GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET GOOGLE_CALLBACK_URL ].map { ENV[it].presence }

raise ArgumentError, "Set all four OIDC environment variables to enable single sign-on." if oidc.any? && !oidc.all?
raise ArgumentError, "Set GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET and GOOGLE_CALLBACK_URL to connect Google Calendar." if google.any? && !google.all?

https_url = lambda do |value, setting|
  url = URI.parse(value)
  return url if url.is_a?(URI::HTTPS) && url.host.present? && !url.userinfo && !url.query && !url.fragment

  raise ArgumentError, "Use an HTTPS URL without credentials, a query or a fragment for #{setting}."
end

# Unset config.x settings read as empty options, which are truthy, so these are always set. Only accounts in
# GOOGLE_WORKSPACE_DOMAIN can connect, when it's set.
Rails.application.config.x.google_calendar = google.all?
Rails.application.config.x.google_client_id, Rails.application.config.x.google_client_secret = google
Rails.application.config.x.google_workspace_domain = (ENV["GOOGLE_WORKSPACE_DOMAIN"].presence&.downcase if google.all?)

if oidc.all? || google.all?
  issuer, oidc_id, oidc_secret, oidc_callback = oidc
  google_id, google_secret, google_callback = google
  callbacks = { "OIDC_CALLBACK_URL" => oidc_callback, "GOOGLE_CALLBACK_URL" => google_callback }.compact
  urls = callbacks.map { |setting, value| https_url.call(value, setting) }
  https_url.call(issuer, "OIDC_ISSUER") if issuer
  origin = urls.first.dup
  origin.path = ""
  OmniAuth.config.full_host = origin.to_s
  # OmniAuth validates the Rails form token before starting the redirect flow.
  OmniAuth.config.request_validation_phase = OmniAuth::AuthenticityTokenProtection.new(key: :_csrf_token)

  Rails.application.config.x.oidc_issuer = issuer

  Rails.application.config.middleware.use OmniAuth::Builder do
    if issuer
      provider :openid_connect, name: "organization",
        issuer: issuer, discovery: true, scope: [ :openid ], pkce: true, client_signing_alg: :RS256,
        client_options: { identifier: oidc_id, secret: oidc_secret, redirect_uri: oidc_callback }
    end

    if google_id
      # Offline access with consent each time, so Google always sends the refresh token the server reads events with.
      provider :openid_connect, name: "google",
        issuer: "https://accounts.google.com", discovery: true, scope: [ :openid, :email, "https://www.googleapis.com/auth/calendar.events.readonly" ],
        pkce: true, client_signing_alg: :RS256, prompt: :consent, hd: Rails.application.config.x.google_workspace_domain,
        extra_authorize_params: { access_type: "offline", include_granted_scopes: "true" },
        client_options: { identifier: google_id, secret: google_secret, redirect_uri: google_callback }
    end
  end
end
