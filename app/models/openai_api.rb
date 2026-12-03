require "net/http"

# What OpenaiTranscriber and OpenaiSummarizer share: how they call OpenAI, and which failures are worth retrying.
# Each includer sets ENDPOINT and READ_TIMEOUT.
module OpenaiApi
  NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNRESET, Errno::ECONNREFUSED, SocketError, OpenSSL::SSL::SSLError, EOFError ].freeze

  private
    def post(body = nil)
      Net::HTTP::Post.new(self.class::ENDPOINT).tap do |request|
        request["Authorization"] = "Bearer #{@api_key}"
        yield request if block_given?
        if body
          request["Content-Type"] = "application/json"
          request.body = body.to_json
        end
      end
    end

    # Returns a successful answer's JSON. Busy or down is worth retrying later; anything else, such as a bad key or
    # model, fails until someone fixes the setting it names.
    def parse(response, failure:, setting:)
      case response
      when Net::HTTPSuccess
        JSON.parse(response.body)
      when Net::HTTPTooManyRequests, Net::HTTPServerError
        raise Recording::TransientError, "OpenAI is busy (HTTP #{response.code})."
      else
        raise Recording::ProcessingError, "#{failure} (HTTP #{response.code}: #{error_message(response)}). " \
          "Check the server's OPENAI_API_KEY and #{setting}."
      end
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
