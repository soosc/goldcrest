class RecordingsController < ApplicationController
  PER_PAGE = 50

  rate_limit to: 20, within: 1.hour, only: :create, with: -> { redirect_to new_recording_path, alert: "That's a lot of uploads. Try again later." }

  before_action :set_recording, only: %i[ show destroy ]

  def index
    @recordings = Current.user.recordings.newest_first.limit(PER_PAGE)
  end

  def show
  end

  def new
    @recording = Current.user.recordings.new
  end

  def create
    @recording = Current.user.recordings.new(recording_params)

    if @recording.save
      redirect_to @recording, notice: "Uploaded. Transcribing and writing notes takes a few minutes."
    else
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    @recording.destroy!
    redirect_to recordings_path, notice: "Deleted #{@recording.title}.", status: :see_other
  end

  private
    def set_recording
      @recording = Current.user.recordings.find(params.expect(:id))
    end

    def recording_params
      params.expect(recording: %i[ title notes template_key microphone_audio meeting_audio ]).tap do |permitted|
        permitted.delete(:title) if permitted[:title].blank?
      end
    end
end
