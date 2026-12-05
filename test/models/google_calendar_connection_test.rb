require "test_helper"

class GoogleCalendarConnectionTest < ActiveSupport::TestCase
  setup { @window = { from: Time.utc(2026, 12, 4), to: Time.utc(2026, 12, 5) } }

  test "keeps its tokens encrypted" do
    connection = connect_google_calendar(users(:one), access_token: "access-token")
    stored = GoogleCalendarConnection.connection.select_one("SELECT refresh_token, access_token FROM google_calendar_connections WHERE id = #{connection.id}")

    assert_not_includes stored.values.join, "refresh-token"
    assert_not_includes stored.values.join, "access-token"
    assert_equal "refresh-token", connection.reload.refresh_token
  end

  test "renews the access token only when it has run out" do
    with_google_calendar do |google|
      connection = connect_google_calendar(users(:one))
      connection.events(**@window)
      connection.events(**@window)
      assert_equal 1, google.refreshes
      assert_equal [ "access-1", "access-1" ], google.requests.pluck(:access_token)

      connection.update!(access_token_expires_at: 1.minute.ago)
      connection.events(**@window)
      assert_equal 2, google.refreshes
      assert_equal @window, google.requests.last.slice(:from, :to)
    end
  end

  test "reads events the way the Mac's calendar does" do
    me = { "email" => "me@example.com", "displayName" => "Sam Lee", "self" => true, "responseStatus" => "accepted" }
    items = [
      google_event(summary: "  Design   review ", description: "<p>Agenda:</p><ul><li>Pricing &amp; plans</li></ul>Bring notes<br>Thanks",
        organizer: { "email" => "priya@example.com", "displayName" => "Priya" },
        attendees: [ me, { "email" => "ROOM@resource.calendar.google.com", "resource" => true },
          { "email" => "alex@example.com", "displayName" => "alex@example.com" },
          { "email" => "kim@example.com", "displayName" => "Kim", "responseStatus" => "declined" } ]),
      google_event(summary: "Offsite", start: nil, finish: nil, "start" => { "date" => "2026-12-04" }, "end" => { "date" => "2026-12-05" }),
      google_event(summary: "Moved", status: "cancelled"),
      google_event(summary: "Declined", attendees: [ me.merge("responseStatus" => "declined") ]),
      google_event(summary: "", attendees: [ me ]),
      google_event(summary: "Bad time", start: "soon")
    ]

    with_google_calendar(GoogleCalendarTestHelper::FakeGoogleCalendar.new(items:)) do
      event = connect_google_calendar(users(:one)).events(**@window).sole

      assert_equal [ "event-design-review", "Design review", Time.utc(2026, 12, 4, 10), Time.utc(2026, 12, 4, 10, 30) ],
        [ event.id, event.title, event.starts_at, event.ends_at ]
      assert_equal "Agenda:\nPricing & plans\nBring notes\nThanks", event.agenda.gsub(/\n+/, "\n")
      assert_equal [ [ "Sam Lee", true ], [ nil, false ], [ "Priya", false ] ], event.attendees.map { [ it.name, it.current_user ] }
    end
  end

  test "renews an access token Google turns down early, once" do
    google = GoogleCalendarTestHelper::FakeGoogleCalendar.new(items: [ google_event ], events_error: GoogleCalendar::ExpiredToken.new("401"))
    with_google_calendar(google) do
      connection = connect_google_calendar(users(:one), access_token: "stale", access_token_expires_at: 1.hour.from_now)

      assert_equal [ "Planning" ], connection.events(**@window).map(&:title)
      assert_equal [ "stale", "access-1" ], google.requests.pluck(:access_token)
      assert_equal "access-1", connection.reload.access_token
    end
  end

  test "lets go of a grant Google revoked" do
    with_google_calendar(GoogleCalendarTestHelper::FakeGoogleCalendar.new(error: GoogleCalendar::Revoked.new("gone"))) do
      connection = connect_google_calendar(users(:one))

      assert_raises(GoogleCalendar::Revoked) { connection.events(**@window) }
      assert_not GoogleCalendarConnection.exists?(connection.id)
    end
  end
end
