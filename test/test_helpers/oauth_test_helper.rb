# PKCE pairs and registered apps for the OAuth tests.
module OauthTestHelper
  CLAUDE_CALLBACK = "https://claude.example/api/mcp/auth_callback".freeze

  def pkce_pair
    verifier = SecureRandom.urlsafe_base64(48)
    [ verifier, Base64.urlsafe_encode64(OpenSSL::Digest::SHA256.digest(verifier), padding: false) ]
  end

  def register_oauth_client(name: "Claude", redirect_uris: [ CLAUDE_CALLBACK ])
    OauthClient.create!(name:, redirect_uris:)
  end

  # A grant for user, as if they approved the app and it traded the code. Returns the token response.
  def connect_oauth_app(user, client = register_oauth_client)
    verifier, challenge = pkce_pair
    code = OauthAuthorizationCode.issue(user:, oauth_client: client, code_challenge: challenge, redirect_uri: client.redirect_uris.first)
    OauthGrant.start(OauthAuthorizationCode.redeem(code: code.code, client:, redirect_uri: nil, code_verifier: verifier))
  end
end

ActiveSupport.on_load(:active_support_test_case) { include OauthTestHelper }
ActiveSupport.on_load(:action_dispatch_integration_test) { include OauthTestHelper }
