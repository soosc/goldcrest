# Runs a failed recording through transcription and notes again.
class Recordings::ProcessingsController < ApplicationController
  rate_limit to: 10, within: 1.hour, with: -> { redirect_to recordings_path, alert: "Try again later." }

  def create
    recording = Current.user.recordings.find(params.expect(:recording_id))

    if recording.retry_processing
      redirect_to recording, notice: "Trying again."
    else
      redirect_to recording, alert: "Only a recording that failed can be tried again."
    end
  end
end
