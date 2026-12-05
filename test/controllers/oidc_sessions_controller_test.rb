require "test_helper"

class OidcSessionsControllerTest < ActionDispatch::IntegrationTest
  ISSUER = "https://identity.example.test".freeze

  setup do
    @previous_issuer = Rails.configuration.x.oidc_issuer
    Rails.configuration.x.oidc_issuer = ISSUER
  end

  teardown do
    Rails.configuration.x.oidc_issuer = @previous_issuer
  end

  test "an invitee can use their linked subject to reach the desktop approval page" do
    person = User.invite("invitee@example.test")
    person.set_oidc_identity(issuer: ISSUER, subject: "invitee-subject")
    device = DeviceAuthorization.start(client_name: "Test desktop")
    get device_approval_path(code: device.display_code)
    assert_redirected_to new_session_path

    get "/auth/organization/callback", env: identity(subject: "invitee-subject")
    assert_redirected_to device_approval_url(code: device.display_code)
    assert person.reload.joined?
    follow_redirect!
    assert_includes response.body, person.email_address

    post device_approval_path, params: { code: device.display_code }
    assert_equal person, device.reload.user
  end

  test "a matching email address cannot sign in without the linked subject" do
    users(:one).set_oidc_identity(issuer: ISSUER, subject: "linked-subject")

    assert_no_difference "Session.count" do
      get "/auth/organization/callback", env: identity(subject: "other-subject")
    end
    assert_redirected_to new_session_path
  end

  test "rejects a direct callback, a different issuer and authentication without an ID token" do
    users(:one).set_oidc_identity(issuer: ISSUER, subject: "linked-subject")
    assert_no_difference "Session.count" do
      get "/auth/organization/callback", params: { uid: "linked-subject" }
      assert_redirected_to new_session_path

      get "/auth/organization/callback", env: identity(subject: "linked-subject", issuer: "https://elsewhere.example.test")
      assert_redirected_to new_session_path

      get "/auth/organization/callback", env: identity(subject: "linked-subject", id_token: nil)
      assert_redirected_to new_session_path
    end
  end

  test "only an admin can change a link and removing it revokes the target account's credentials" do
    person = users(:two)
    sign_in_as person
    patch user_oidc_identity_path(person), params: { user: { oidc_subject: "new-subject" } }
    assert_response :not_found
    assert_nil person.reload.oidc_subject

    sign_in_as users(:one)
    patch user_oidc_identity_path(person), params: { user: { oidc_subject: "new-subject" } }
    assert_redirected_to users_path
    assert_equal ISSUER, person.reload.oidc_issuer
    assert_equal "new-subject", person.oidc_subject

    device = DeviceAuthorization.start(client_name: "Test desktop")
    device.approve(person)
    patch user_oidc_identity_path(person), params: { user: { oidc_subject: "" } }
    assert_redirected_to users_path
    assert_nil person.reload.oidc_subject
    assert_empty person.sessions
    assert_empty person.api_tokens
    assert_not DeviceAuthorization.exists?(device.id)
    assert users(:one).api_tokens.exists?
  end

  private
    def identity(subject:, issuer: ISSUER, id_token: "verified in middleware")
      {
        "omniauth.auth" => OmniAuth::AuthHash.new(
          provider: "organization", uid: subject, info: { email: users(:one).email_address },
          extra: { raw_info: { iss: issuer } }, credentials: { id_token: id_token }
        )
      }
    end
end
