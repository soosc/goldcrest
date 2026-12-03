require "net/http"

# What OpenrouterTranscriber and OpenrouterSummarizer share: how they call OpenRouter, and which failures are worth
# retrying. Each includer sets ENDPOINT and READ_TIMEOUT.
module OpenrouterApi
  NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNRESET, Errno::ECONNREFUSED, SocketError, OpenSSL::SSL::SSLError, EOFError ].freeze

  private
    def post(body)
      Net::HTTP::Post.new(self.class::ENDPOINT).tap do |request|
        request["Authorization"] = "Bearer #{@api_key}"
        request["Content-Type"] = "application/json"
        request.body = body.to_json
      end
    end

    # Returns a successful answer's JSON. A timeout, rate limit or provider outage is worth retrying later; anything
    # else, such as a bad key or model, fails until someone fixes it.
    def parse(response, failure:, setting:)
      case response.code.to_i
      when 200..299 then answer_from(response)
      when 402 then raise Recording::ProcessingError, "The OpenRouter account is out of credits. Add some at openrouter.ai, then try again."
      when 408, 429, 500.. then raise Recording::TransientError, "OpenRouter couldn't answer right now (HTTP #{response.code}: #{error_message(response)})."
      else
        raise Recording::ProcessingError, "#{failure} (HTTP #{response.code}: #{error_message(response)}). " \
          "Check the server's OPENROUTER_API_KEY and #{setting}."
      end
    end

    # OpenRouter sends 200 as soon as a provider takes the request, so a provider that fails afterwards shows up as an
    # error in a successful answer.
    def answer_from(response)
      answer = JSON.parse(response.body)
      raise Recording::TransientError, "OpenRouter's provider failed (#{answer.dig("error", "message").to_s.truncate(200)})." if answer["error"]

      answer
    end

    # Tests replace this, so they never reach the network.
    def deliver(request)
      endpoint = self.class::ENDPOINT
      Net::HTTP.start(endpoint.host, endpoint.port, use_ssl: true, open_timeout: 10, read_timeout: self.class::READ_TIMEOUT) do |http|
        http.request(request)
      end
    end

    def error_message(response)
      JSON.parse(response.body.to_s).dig("error", "message").to_s.truncate(200).presence || "no details"
    rescue JSON::ParserError
      "no details"
    end
end
