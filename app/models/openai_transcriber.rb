# Transcribes short WAV pieces with OpenAI's speech-to-text API. Its current model returns text without timestamps, so
# each piece is 30 seconds or less and its words are timed from where the piece starts.
class OpenaiTranscriber
  include OpenaiApi

  ENDPOINT = URI("https://api.openai.com/v1/audio/transcriptions").freeze
  READ_TIMEOUT = 120

  def initialize(api_key: Rails.configuration.x.openai_api_key, model: Rails.configuration.x.transcription_model)
    @api_key = api_key
    @model = model
  end

  def transcribe(wav)
    raise Recording::ProcessingError, "Set OPENAI_API_KEY on the server so it can transcribe recordings." if @api_key.blank?

    answer = parse(deliver(request_for(wav)), failure: "OpenAI couldn't transcribe the audio", setting: "OPENAI_TRANSCRIPTION_MODEL")
    answer.fetch("text", "").to_s.strip
  rescue *NETWORK_ERRORS => error
    raise Recording::TransientError, "Couldn't reach OpenAI (#{error.class})."
  rescue JSON::ParserError
    raise Recording::TransientError, "OpenAI sent a transcription that wasn't JSON."
  end

  private
    def request_for(wav)
      post do |request|
        request.set_form([
          [ "file", StringIO.new(wav), { filename: "audio.wav", content_type: "audio/wav" } ],
          [ "model", @model ],
          [ "response_format", "json" ]
        ], "multipart/form-data")
      end
    end
end
