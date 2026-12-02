# Lets the desktop app try a failed recording again.
class Api::V1::Recordings::ProcessingsController < Api::V1::BaseController
  rate_limit to: 10, within: 1.hour, name: "retries",
    with: -> { render_error "Too many retries. Try again later.", :too_many_requests }

  def create
    @recording = Current.user.recordings.find(params[:recording_id])

    if @recording.retry_processing
      render "api/v1/recordings/show", status: :accepted
    else
      render_error "Only a recording that failed can be tried again.", :conflict
    end
  end
end
