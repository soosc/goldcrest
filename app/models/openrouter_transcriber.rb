# Transcribes short WAV pieces with OpenRouter's speech-to-text API. Its default model returns text without timestamps,
# so each piece is 30 seconds or less and its words are timed from where the piece starts. A piece that short is about
# 1 MB, well under what the API takes, and finishes inside the providers' 60-second limit.
class OpenrouterTranscriber
  include OpenrouterApi

  ENDPOINT = URI("https://openrouter.ai/api/v1/audio/transcriptions").freeze
  READ_TIMEOUT = 120

  def initialize(api_key: Rails.configuration.x.openrouter_api_key, model: Rails.configuration.x.transcription_model)
    @api_key = api_key
    @model = model
  end

  def transcribe(wav)
    raise Recording::ProcessingError, "Set OPENROUTER_API_KEY on the server so it can transcribe recordings." if @api_key.blank?

    answer = parse(deliver(request_for(wav)), failure: "OpenRouter couldn't transcribe the audio", setting: "OPENROUTER_TRANSCRIPTION_MODEL")
    answer.fetch("text", "").to_s.strip
  rescue *NETWORK_ERRORS => error
    raise Recording::TransientError, "Couldn't reach OpenRouter (#{error.class})."
  rescue JSON::ParserError
    raise Recording::TransientError, "OpenRouter sent a transcription that wasn't JSON."
  end

  private
    def request_for(wav)
      post(model: @model, input_audio: { data: Base64.strict_encode64(wav), format: "wav" })
    end
end
