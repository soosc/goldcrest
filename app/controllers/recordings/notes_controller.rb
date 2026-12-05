# Lets the owner edit a meeting's enhanced notes as plain text.
class Recordings::NotesController < ApplicationController
  before_action :set_recording

  def edit
    @text = @recording.enhanced_notes_text
  end

  def update
    @text = params.expect(recording: [ :enhanced_notes_text ])[:enhanced_notes_text].to_s

    if @recording.edit_enhanced_notes(@text)
      redirect_to @recording, notice: "Saved your notes.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  private
    # Notes being written would replace the edits, so they wait until the meeting is ready.
    def set_recording
      @recording = Current.user.recordings.find(params.expect(:recording_id))
      redirect_to @recording, alert: "You can edit the notes once they're written." unless @recording.status == "ready"
    end
end
