require "test_helper"

class GoogleCalendarsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:one) }

  test "is hidden unless the server has a Google client" do
    get google_calendar_path
    assert_response :not_found
    get root_path
    assert_select "nav a", text: "Calendar", count: 0
  end

  test "connects Google Calendar from Google's answer and disconnects it" do
    with_google_calendar do
      get google_calendar_path
      assert_select "form[action='/auth/google'] button", "Connect Google Calendar"
      assert_select "nav a", "Calendar"

      get "/auth/google/callback", env: grant
      assert_redirected_to google_calendar_path
      connection = users(:one).reload.google_calendar_connection
      assert_equal [ "sam@example.com", "refresh-token", "access-token" ], [ connection.email, connection.refresh_token, connection.access_token ]
      assert_in_delta 59.minutes.from_now, connection.access_token_expires_at, 5

      follow_redirect!
      assert_select "strong", "sam@example.com"

      get "/auth/google/callback", env: grant(refresh_token: "newer-token")
      assert_equal "newer-token", connection.reload.refresh_token

      delete google_calendar_path
      assert_redirected_to google_calendar_path
      assert_nil users(:one).reload.google_calendar_connection
    end
  end

  test "turns away grants it can't use" do
    with_google_calendar(domain: "example.com") do
      {
        grant(provider: "organization") => "didn’t confirm",
        grant(email_verified: false) => "didn’t confirm",
        grant(hd: "elsewhere.com") => "example.com Google Workspace account",
        grant(scope: "openid email") => "see your calendar events",
        grant(refresh_token: nil) => "lasting access"
      }.each do |env, message|
        get "/auth/google/callback", env: env
        assert_redirected_to google_calendar_path
        assert_includes flash[:alert], message
      end
      get "/auth/google/callback"
      assert_includes flash[:alert], "didn’t confirm"

      assert_nil users(:one).reload.google_calendar_connection
    end
  end

  test "says when Google's sign-in didn't finish" do
    with_google_calendar do
      get "/auth/failure", params: { strategy: "google", message: "access_denied" }
      assert_redirected_to google_calendar_path

      sign_out
      get "/auth/failure", params: { strategy: "google" }
      assert_redirected_to new_session_path
    end
  end

  private
    def grant(provider: "google", email_verified: true, hd: "example.com", scope: "openid email #{GoogleCalendar::SCOPE}", refresh_token: "refresh-token")
      { "omniauth.auth" => OmniAuth::AuthHash.new(
        provider:, uid: "google-subject", info: { email: "sam@example.com" },
        credentials: { token: "access-token", refresh_token:, expires_in: 3600, scope: },
        extra: { raw_info: { email: "sam@example.com", email_verified:, hd: } }
      ) }
    end
end
