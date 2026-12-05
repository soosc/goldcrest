# Stands in for Google: GoogleCalendarConnection.client answers from canned events and counts token renewals.
module GoogleCalendarTestHelper
  class FakeGoogleCalendar
    attr_reader :refreshes, :requests

    # error is raised by every call; events_error only by the next call to events.
    def initialize(items: [], error: nil, events_error: nil)
      @items, @error, @events_error, @refreshes, @requests = items, error, events_error, 0, []
    end

    def refresh(_refresh_token)
      raise @error if @error

      @refreshes += 1
      { "access_token" => "access-#{@refreshes}", "expires_in" => 3600 }
    end

    def events(access_token, from:, to:)
      raise @error if @error

      @requests << { access_token:, from:, to: }
      error, @events_error = @events_error, nil
      raise error if error

      @items
    end
  end

  def with_google_calendar(client = FakeGoogleCalendar.new, domain: nil)
    config = Rails.configuration.x
    previous = [ config.google_calendar, config.google_workspace_domain ]
    config.google_calendar, config.google_workspace_domain = true, domain
    GoogleCalendarConnection.client = client
    yield client
  ensure
    config.google_calendar, config.google_workspace_domain = previous
    GoogleCalendarConnection.client = nil
  end

  def connect_google_calendar(user, **attributes)
    user.create_google_calendar_connection!(email: "#{user.email_address}", refresh_token: "refresh-token", **attributes)
  end

  # A Google Calendar event resource with the fields Goldcrest reads.
  def google_event(summary: "Planning", start: "2026-12-04T10:00:00Z", finish: "2026-12-04T10:30:00Z", **fields)
    { "id" => "event-#{summary.parameterize}", "summary" => summary, "status" => "confirmed",
      "start" => { "dateTime" => start }, "end" => { "dateTime" => finish } }.merge(fields.stringify_keys)
  end
end

ActiveSupport.on_load(:active_support_test_case) { include GoogleCalendarTestHelper }
ActiveSupport.on_load(:action_dispatch_integration_test) { include GoogleCalendarTestHelper }
