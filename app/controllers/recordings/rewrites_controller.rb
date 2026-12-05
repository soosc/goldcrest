# Writes a meeting's notes again from its transcript and the owner's typed notes, with the same template or another.
class Recordings::RewritesController < ApplicationController
  rate_limit to: 10, within: 1.hour, with: -> { redirect_to recordings_path, alert: "That's a lot of rewrites. Try again later." }

  def create
    recording = Current.user.recordings.find(params.expect(:recording_id))

    template = chosen_template
    if template == :unusable
      redirect_to recording, alert: "Choose a template you can use, or none."
    elsif recording.rewrite_notes(template:)
      redirect_to recording, notice: "Writing the notes again. This page updates itself."
    else
      redirect_to recording, alert: "Notes can be written again once the meeting is ready."
    end
  end

  private
    # :unchanged keeps the meeting's template, nil means none, and :unusable is a template this person can't use.
    def chosen_template
      case params[:template]
      when nil, "same" then :unchanged
      when "" then nil
      else NoteTemplate.for(Current.user, params[:template]) || :unusable
      end
    end
end
