class Api::V1::RecordingsController < Api::V1::BaseController
  DEFAULT_LIMIT = 25
  MAX_LIMIT = 100

  rate_limit to: 30, within: 1.hour, only: :create, name: "uploads",
    with: -> { render_error "Too many uploads. Try again later.", :too_many_requests }

  def index
    @recordings = Current.user.recordings.newest_first.limit(limit)
  end

  def show
    @recording = Current.user.recordings.find(params[:id])
  end

  # Takes multipart form data: one or both audio tracks as WAV files, plus optional title, started_at, notes and the
  # desktop app's own draft transcript.
  def create
    @recording = Current.user.recordings.new(recording_params)

    if @recording.save
      render :show, status: :created, location: api_v1_recording_url(@recording)
    else
      render_error "The recording couldn't be saved.", :unprocessable_content, details: @recording.errors.full_messages
    end
  end

  private
    def recording_params
      params.permit(:title, :started_at, :notes, :draft_transcript, :microphone_audio, :meeting_audio).tap do |permitted|
        permitted.delete(:title) if permitted[:title].blank?
      end
    end

    def limit
      Integer(params[:limit], exception: false).to_i.then { |value| value.positive? ? value.clamp(1, MAX_LIMIT) : DEFAULT_LIMIT }
    end
end
