require "test_helper"

class DeviceAuthorizationTest < ActiveSupport::TestCase
  test "starts pending with a secret device code and a short code to show" do
    authorization = DeviceAuthorization.start(client_name: "  Goldcrest on   Sam's Mac ")

    assert_equal :pending, authorization.state
    assert_equal "Goldcrest on Sam's Mac", authorization.client_name
    assert_match(/\A[B-Z&&[^AEIOUY]]{4}-[B-Z&&[^AEIOUY]]{4}\z/, authorization.display_code)
    assert_equal authorization, DeviceAuthorization.for_device_code(authorization.device_code)
    assert_not_equal authorization.device_code, authorization.device_code_digest
  end

  test "names itself when the app doesn't, and cuts a long name to fit" do
    assert_equal DeviceAuthorization::DEFAULT_CLIENT_NAME, DeviceAuthorization.start(client_name: "").client_name
    assert_equal 100, DeviceAuthorization.start(client_name: "x" * 500).client_name.length
  end

  test "finds a code however it was typed" do
    authorization = DeviceAuthorization.start(client_name: "Mac")

    assert_equal authorization, DeviceAuthorization.for_user_code(authorization.display_code.downcase.delete("-"))
    assert_nil DeviceAuthorization.for_user_code("")
  end

  test "an approved request gives one API token for the approver, once" do
    authorization = DeviceAuthorization.start(client_name: "Work Mac")

    assert authorization.approve(users(:two))
    api_token = authorization.redeem

    assert_equal users(:two), ApiToken.authenticate(api_token.plaintext).user
    assert_equal "Work Mac", api_token.name
    assert_equal :redeemed, authorization.reload.state
    assert_nil authorization.redeem
  end

  test "a denied, expired or unapproved request gives no token" do
    pending = DeviceAuthorization.start(client_name: "Mac")
    assert_nil pending.redeem

    denied = DeviceAuthorization.start(client_name: "Mac")
    assert denied.deny
    assert_not denied.approve(users(:one))
    assert_equal :denied, denied.state

    expired = DeviceAuthorization.start(client_name: "Mac")
    travel DeviceAuthorization::LIFETIME + 1.second do
      assert_equal :expired, expired.state
      assert_not expired.approve(users(:one))
    end
  end

  test "an account at its token limit gets an error instead of a token" do
    authorization = DeviceAuthorization.start(client_name: "Mac")
    authorization.approve(users(:one))

    stub_const(ApiToken, :MAX_PER_USER, users(:one).api_tokens.count) do
      api_token = authorization.redeem

      assert_not api_token.persisted?
      assert_equal :approved, authorization.reload.state
    end
  end

  test "starting a request clears out ones that ended over a day ago" do
    old = DeviceAuthorization.start(client_name: "Mac")

    travel 2.days do
      DeviceAuthorization.start(client_name: "Mac")
    end

    assert_not DeviceAuthorization.exists?(old.id)
  end

  test "a request gives no token once its account is relinked to another identity or removed" do
    issuer = "https://idp.example.com"
    users(:two).set_oidc_identity(issuer:, subject: "first")
    relinked = DeviceAuthorization.start(client_name: "Mac")
    assert relinked.approve(users(:two))
    assert users(:two).set_oidc_identity(issuer:, subject: "second")

    person = User.invite("leaver@example.com")
    removed = DeviceAuthorization.start(client_name: "Mac")
    assert removed.approve(person)
    person.destroy!

    assert_no_difference -> { ApiToken.count } do
      assert_nil relinked.redeem
      assert_nil removed.redeem
    end
  end
end
