require "test_helper"

class Api::CalendarEventsTest < ActionDispatch::IntegrationTest
  test "says when no Google Calendar is connected" do
    get api_v1_calendar_events_path, headers: api_headers

    assert_response :success
    assert_equal({ "connected" => false, "events" => [] }, response.parsed_body)
  end

  test "returns the connected calendar's events between two times" do
    items = [ google_event(attendees: [ { "email" => "sam@example.com", "displayName" => "Sam", "self" => true }, { "email" => "priya@example.com", "displayName" => "Priya" } ]) ]
    with_google_calendar(GoogleCalendarTestHelper::FakeGoogleCalendar.new(items:)) do |google|
      connect_google_calendar(users(:one))
      from, to = Time.utc(2026, 12, 4).to_i, Time.utc(2026, 12, 5).to_i

      get api_v1_calendar_events_path(from:, until: to), headers: api_headers

      assert_response :success
      assert_equal({ "connected" => true, "events" => [ {
        "id" => "event-planning", "title" => "Planning", "starts_at" => Time.utc(2026, 12, 4, 10).to_f, "ends_at" => Time.utc(2026, 12, 4, 10, 30).to_f,
        "agenda" => nil, "attendees" => [ { "name" => "Sam", "current_user" => true }, { "name" => "Priya", "current_user" => false } ]
      } ] }, response.parsed_body)
      assert_equal [ Time.zone.at(from), Time.zone.at(to) ], google.requests.sole.values_at(:from, :to)
    end
  end

  test "only reads the token owner's calendar" do
    with_google_calendar do |google|
      connect_google_calendar(users(:two))
      get api_v1_calendar_events_path, headers: api_headers

      assert_equal false, response.parsed_body["connected"]
      assert_empty google.requests
    end
  end

  test "turns down bad times" do
    with_google_calendar do
      connect_google_calendar(users(:one))
      [ { from: "soon" }, { from: 100, until: 50 }, { from: 0, until: 8.days.to_i }, { until: "Infinity" } ].each do |times|
        get api_v1_calendar_events_path(times), headers: api_headers
        assert_response :bad_request, times.inspect
      end
    end
  end

  test "says when access ended or Google failed" do
    with_google_calendar(GoogleCalendarTestHelper::FakeGoogleCalendar.new(error: GoogleCalendar::Revoked.new("gone"))) do
      connect_google_calendar(users(:one))
      get api_v1_calendar_events_path, headers: api_headers
      assert_response :success
      assert_equal false, response.parsed_body["connected"]
      assert_includes response.parsed_body["error"], "Connect it again"
    end

    with_google_calendar(GoogleCalendarTestHelper::FakeGoogleCalendar.new(error: GoogleCalendar::Error.new("Google Calendar couldn't answer (HTTP 503)."))) do
      connect_google_calendar(users(:one))
      get api_v1_calendar_events_path, headers: api_headers
      assert_response :bad_gateway
      assert_equal "Google Calendar couldn't answer (HTTP 503).", response.parsed_body["error"]
    end
  end
end
