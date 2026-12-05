require "test_helper"

class GoogleCalendarTest < ActiveSupport::TestCase
  test "renews an access token with the refresh token" do
    calendar, sent = answering(200, { access_token: "new-token", expires_in: 3599, scope: GoogleCalendar::SCOPE })

    assert_equal({ "access_token" => "new-token", "expires_in" => 3599 }, calendar.refresh("refresh-token"))
    assert_equal GoogleCalendar::TOKEN_ENDPOINT.to_s, sent.first.uri.to_s
    assert_equal({ "client_id" => "client-id", "client_secret" => "client-secret", "refresh_token" => "refresh-token", "grant_type" => "refresh_token" },
      URI.decode_www_form(sent.first.body).to_h)
  end

  test "says when the grant is gone, and when Google fails" do
    assert_raises(GoogleCalendar::Revoked) { answering(400, { error: "invalid_grant" }).first.refresh("refresh-token") }
    assert_raises(GoogleCalendar::Error) { answering(400, { error: "invalid_client" }).first.refresh("refresh-token") }
    assert_raises(GoogleCalendar::Error) { answering(200, "not json").first.refresh("refresh-token") }
    assert_raises(GoogleCalendar::Error) { answering(503, {}).first.refresh("refresh-token") }
  end

  test "lists the primary calendar's events between two times, recurring ones expanded" do
    calendar, sent = answering(200, { items: [ { id: "one" } ] })
    from, to = Time.utc(2026, 12, 4, 0), Time.utc(2026, 12, 5, 0)

    assert_equal [ { "id" => "one" } ], calendar.events("access-token", from:, to:)
    request = sent.first
    assert_equal "Bearer access-token", request["Authorization"]
    assert_equal({ "timeMin" => from.iso8601, "timeMax" => to.iso8601, "singleEvents" => "true", "orderBy" => "startTime", "maxResults" => "250" },
      URI.decode_www_form(request.uri.query).to_h)
  end

  test "says when Google turns down the access token or can't answer" do
    window = { from: 1.hour.ago, to: 1.hour.from_now }
    assert_raises(GoogleCalendar::ExpiredToken) { answering(401, {}).first.events("access-token", **window) }
    assert_raises(GoogleCalendar::Error) { answering(500, {}).first.events("access-token", **window) }
  end

  test "turns network failures into errors worth retrying" do
    calendar = GoogleCalendar.new(client_id: "client-id", client_secret: "client-secret")
    stub_const(GoogleCalendar, :TOKEN_ENDPOINT, URI("https://127.0.0.1:1/token")) do
      error = assert_raises(GoogleCalendar::Error) { calendar.refresh("refresh-token") }
      assert_includes error.message, "Couldn't reach Google"
    end
  end

  private
    def answering(code, body)
      calendar = GoogleCalendar.new(client_id: "client-id", client_secret: "client-secret")
      sent = []
      response = openrouter_response(code, body.is_a?(String) ? body : body.to_json)
      calendar.define_singleton_method(:deliver) { |request| sent << request and response }
      [ calendar, sent ]
    end
end
