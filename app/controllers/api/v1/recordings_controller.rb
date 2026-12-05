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
  # desktop app's own draft transcript. notes_typed_at_ms is a JSON array saying when each line of notes was typed.
  # template is a key from GET /api/v1/templates, or empty for none; left out, the owner's default is used. When
  # the server is set to transcribe on the desktop, transcript_segments carries the Mac's transcript as a JSON array,
  # and the audio is optional or turned away, as GET /api/v1/settings says.
  def create
    @recording = Current.user.recordings.new(recording_params)
    @recording.template_key = params[:template].to_s if params.key?(:template)
    @recording.calendar_attendees = json_param(:calendar_attendees) if params.key?(:calendar_attendees)
    @recording.desktop_transcript = json_param(:transcript_segments) if params.key?(:transcript_segments)
    @recording.notes_typed_at_ms = typed_at_times if params.key?(:notes_typed_at_ms)

    if @recording.save
      render :show, status: :created, location: api_v1_recording_url(@recording)
    else
      render_error "The recording couldn't be saved.", :unprocessable_content, details: @recording.errors.full_messages
    end
  rescue JSON::ParserError => error
    render_error "Send #{error.message} as a JSON array.", :bad_request
  end

  private
    # A form field sent as nested params isn't JSON text, so it's turned away like text that doesn't parse. The error
    # names the field, for the response.
    def json_param(name)
      value = params[name]
      raise JSON::ParserError, name.to_s unless value.is_a?(String)

      JSON.parse(value)
    rescue JSON::ParserError
      raise JSON::ParserError, name.to_s
    end

    def typed_at_times
      json_param(:notes_typed_at_ms).tap { |times| raise JSON::ParserError, "notes_typed_at_ms" unless times.is_a?(Array) }
    end

    def recording_params
      params.permit(:title, :started_at, :notes, :draft_transcript, :microphone_audio, :meeting_audio).tap do |permitted|
        permitted.delete(:title) if permitted[:title].blank?
      end
    end

    def limit
      Integer(params[:limit], exception: false).to_i.then { |value| value.positive? ? value.clamp(1, MAX_LIMIT) : DEFAULT_LIMIT }
    end
end
