class Api::V1::MeetingBriefsController < Api::V1::BaseController
  rate_limit to: 30, within: 1.minute, name: "briefs",
    with: -> { render_error "Too many brief requests. Try again shortly.", :too_many_requests }

  def create
    permitted = params.permit(:title, attendee_names: [])
    brief = Recording::MeetingBrief.new(user: Current.user, title: permitted[:title], attendee_names: permitted.fetch(:attendee_names, []))
    if brief.valid?
      render json: { meetings: brief.meetings }
    else
      render_error "The meeting details are invalid.", :unprocessable_content, details: brief.errors.full_messages
    end
  end
end
