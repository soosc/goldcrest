# Connects a person's Google Calendar, so the desktop app can match recordings to their Google meetings. Google's
# sign-in comes back to create, through OmniAuth, with the grant to read their calendar.
class GoogleCalendarsController < ApplicationController
  before_action :require_google_calendar
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to google_calendar_path, alert: "Try again later." }

  def show
    @connection = Current.user.google_calendar_connection
  end

  def create
    grant = GoogleCalendarConnection::Grant.new(request.env["omniauth.auth"])
    return redirect_to(google_calendar_path, alert: grant.problem) if grant.problem

    (Current.user.google_calendar_connection || Current.user.build_google_calendar_connection).update!(grant.attributes)
    redirect_to google_calendar_path, notice: "Google Calendar is connected."
  end

  def destroy
    Current.user.google_calendar_connection&.destroy!
    redirect_to google_calendar_path, notice: "Google Calendar is disconnected. You can also remove Goldcrest’s access in your Google account.", status: :see_other
  end

  private
    def require_google_calendar
      head :not_found unless Rails.configuration.x.google_calendar
    end
end
