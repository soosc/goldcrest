# Writes a meeting's notes again from its transcript and the owner's typed notes.
class Recordings::RewritesController < ApplicationController
  rate_limit to: 10, within: 1.hour, with: -> { redirect_to recordings_path, alert: "That's a lot of rewrites. Try again later." }

  def create
    recording = Current.user.recordings.find(params.expect(:recording_id))

    if recording.rewrite_notes
      redirect_to recording, notice: "Writing the notes again. This page updates itself."
    else
      redirect_to recording, alert: "Notes can be written again once the meeting is ready."
    end
  end
end
