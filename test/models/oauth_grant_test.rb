require "test_helper"

class OauthGrantTest < ActiveSupport::TestCase
  setup { @client = register_oauth_client }

  test "a code works once, within five minutes, for its app, redirect and PKCE verifier" do
    verifier, challenge = pkce_pair
    issue = -> { OauthAuthorizationCode.issue(user: users(:one), oauth_client: @client, code_challenge: challenge, redirect_uri: OauthTestHelper::CLAUDE_CALLBACK) }
    redeem = ->(code, **changes) { OauthAuthorizationCode.redeem(code:, client: @client, redirect_uri: OauthTestHelper::CLAUDE_CALLBACK, code_verifier: verifier, **changes) }

    code = issue.call.code
    assert_equal users(:one), redeem.call(code).user
    assert_nil redeem.call(code), "a code is used up"

    assert_nil redeem.call(issue.call.code, code_verifier: pkce_pair.first)
    assert_nil redeem.call(issue.call.code, client: register_oauth_client(name: "Other"))
    assert_nil redeem.call(issue.call.code, redirect_uri: "https://claude.example/elsewhere")
    assert_nil redeem.call(issue.call.code, code_verifier: "short")
    assert_nil redeem.call("")
    code = issue.call.code
    travel 6.minutes do
      assert_nil redeem.call(code)
    end

    assert_not OauthAuthorizationCode.new(user: users(:one), oauth_client: @client, code_challenge: "plain", redirect_uri: "x").valid?
  end

  test "issues hour-long access tokens that only the MCP server takes" do
    tokens = connect_oauth_app(users(:one), @client)

    assert_equal [ "Bearer", 3600, "meetings:read" ], tokens.values_at(:token_type, :expires_in, :scope)
    assert_equal users(:one), ApiToken.authenticate(tokens[:access_token], oauth: true).user
    assert_nil ApiToken.authenticate(tokens[:access_token])
    travel 61.minutes do
      assert_nil ApiToken.authenticate(tokens[:access_token], oauth: true)
    end
  end

  test "turns the refresh token over each time, and keeps one grant per app" do
    first = connect_oauth_app(users(:one), @client)
    second = OauthGrant.refresh(first[:refresh_token], client: @client)

    assert_not_equal first[:refresh_token], second[:refresh_token]
    assert_nil OauthGrant.refresh(first[:refresh_token], client: @client)
    assert_nil OauthGrant.refresh(second[:refresh_token], client: register_oauth_client(name: "Other"))
    assert_nil OauthGrant.refresh("", client: @client)
    assert ApiToken.authenticate(first[:access_token], oauth: true), "earlier access tokens last until they run out"

    connect_oauth_app(users(:one), @client)
    assert_equal 1, users(:one).oauth_grants.count
  end

  test "refresh tokens run out after 90 days" do
    tokens = connect_oauth_app(users(:one), @client)
    travel 91.days do
      assert_nil OauthGrant.refresh(tokens[:refresh_token], client: @client)
    end
  end

  test "caps the apps a person can connect, and their own tokens apart" do
    stub_const(OauthGrant, :MAX_PER_USER, 1) do
      connect_oauth_app(users(:one), @client)
      other = register_oauth_client(name: "Other")

      assert_not OauthGrant.room_for?(users(:one), other)
      assert OauthGrant.room_for?(users(:one), @client)
      assert_raises(ActiveRecord::RecordInvalid) { connect_oauth_app(users(:one), other) }
    end

    stub_const(ApiToken, :MAX_PER_USER, 1) do
      assert_raises(ActiveRecord::RecordInvalid, "the fixture token fills the limit") { users(:one).api_tokens.create!(name: "Second") }
      assert_equal 1, users(:one).api_tokens.personal.count
    end
  end

  test "disconnecting, or relinking the person's SSO identity, ends the app's tokens" do
    tokens = connect_oauth_app(users(:one), @client)
    users(:one).oauth_grants.sole.destroy!
    assert_nil ApiToken.authenticate(tokens[:access_token], oauth: true)

    tokens = connect_oauth_app(users(:one), @client)
    users(:one).set_oidc_identity(issuer: "https://identity.example.test", subject: "first")
    users(:one).set_oidc_identity(issuer: "https://identity.example.test", subject: "second")
    assert_nil ApiToken.authenticate(tokens[:access_token], oauth: true)
    assert_empty users(:one).oauth_grants
  end
end
