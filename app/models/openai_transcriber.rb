require "net/http"

# Transcribes short WAV pieces with OpenAI's speech-to-text API. Its current model returns text without timestamps, so
# each piece is 30 seconds or less and its words are timed from where the piece starts.
class OpenaiTranscriber
  ENDPOINT = URI("https://api.openai.com/v1/audio/transcriptions").freeze
  NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNRESET, Errno::ECONNREFUSED, SocketError, OpenSSL::SSL::SSLError, EOFError ].freeze

  def initialize(api_key: Rails.configuration.x.openai_api_key, model: Rails.configuration.x.transcription_model)
    @api_key = api_key
    @model = model
  end

  def transcribe(wav)
    raise Recording::ProcessingError, "Set OPENAI_API_KEY on the server so it can transcribe recordings." if @api_key.blank?

    response = deliver(request_for(wav))
    case response
    when Net::HTTPSuccess
      JSON.parse(response.body).fetch("text", "").to_s.strip
    when Net::HTTPTooManyRequests, Net::HTTPServerError
      raise Recording::TransientError, "OpenAI is busy (HTTP #{response.code})."
    else
      raise Recording::ProcessingError, "OpenAI couldn't transcribe the audio (HTTP #{response.code}: #{error_message(response)}). " \
        "Check the server's OPENAI_API_KEY and OPENAI_TRANSCRIPTION_MODEL."
    end
  rescue *NETWORK_ERRORS => error
    raise Recording::TransientError, "Couldn't reach OpenAI (#{error.class})."
  rescue JSON::ParserError
    raise Recording::TransientError, "OpenAI sent a transcription that wasn't JSON."
  end

  private
    def request_for(wav)
      Net::HTTP::Post.new(ENDPOINT).tap do |request|
        request["Authorization"] = "Bearer #{@api_key}"
        request.set_form([
          [ "file", StringIO.new(wav), { filename: "audio.wav", content_type: "audio/wav" } ],
          [ "model", @model ],
          [ "response_format", "json" ]
        ], "multipart/form-data")
      end
    end

    # Tests replace this, so they never reach the network.
    def deliver(request)
      Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 10, read_timeout: 120) do |http|
        http.request(request)
      end
    end

    def error_message(response)
      JSON.parse(response.body.to_s).dig("error", "message").to_s.truncate(200).presence || "no details"
    rescue JSON::ParserError
      "no details"
    end
end
