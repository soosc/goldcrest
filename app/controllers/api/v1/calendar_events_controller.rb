# The events on the person's connected Google Calendar, for the desktop app to match a recording to its meeting.
class Api::V1::CalendarEventsController < Api::V1::BaseController
  MAX_SPAN = 7.days
  InvalidWindow = Class.new(StandardError)

  rate_limit to: 30, within: 1.minute, name: "calendar",
    with: -> { render_error "Too many calendar requests. Try again shortly.", :too_many_requests }

  def index
    connection = Current.user.google_calendar_connection
    return render(json: { connected: false, events: [] }) unless connection

    from, to = window
    @events = connection.events(from:, to:)
  rescue InvalidWindow => error
    render_error error.message, :bad_request
  rescue GoogleCalendar::Revoked
    render json: { connected: false, events: [], error: "Google Calendar access ended. Connect it again on the server’s Calendar page." }
  rescue GoogleCalendar::Error => error
    render_error error.message, :bad_gateway
  end

  private
    # from and until, in seconds since 1970 as the desktop app counts, or from 12 hours ago to a day ahead.
    def window
      from, to = time_param(:from) || 12.hours.ago, time_param(:until) || 24.hours.from_now
      raise InvalidWindow, "until must be after from, and at most 7 days later." unless to > from && to - from <= MAX_SPAN

      [ from, to ]
    end

    def time_param(name)
      return if params[name].blank?

      seconds = Float(params[name], exception: false)
      raise InvalidWindow, "from and until must be seconds since 1970." unless seconds&.finite?

      Time.zone.at(seconds)
    end
end
