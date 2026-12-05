# Answers Model Context Protocol requests from AI tools such as Claude, ChatGPT or Cursor, for one user: JSON-RPC 2.0
# messages over MCP's streamable HTTP transport, one message per request, with no sessions. It offers read-only tools
# over the user's meetings (Mcp::Tools).
class Mcp::Server
  # Newest first. A client asking for a version this doesn't know gets the newest, and decides whether it can use it.
  PROTOCOL_VERSIONS = %w[ 2025-11-25 2025-06-18 2025-03-26 ].freeze
  INSTRUCTIONS = <<~TEXT.squish.freeze
    Goldcrest keeps the user's meeting recordings with their notes: a summary, decisions, action items, follow-ups,
    notes written around what they typed during the meeting, and the transcript. To answer a question about their
    meetings, start with search_meetings, which returns the notes and transcript passages that match; try other words
    if it misses. Read around a passage with get_transcript, and use get_meeting for a meeting's full notes. Use
    list_meetings to browse by date and list_action_items for who owes what. When you rely on a meeting, cite it with
    its url, and a moment in it with the passage's url.
  TEXT

  PARSE_ERROR = -32_700
  INVALID_REQUEST = -32_600
  METHOD_NOT_FOUND = -32_601
  INVALID_PARAMS = -32_602

  # Raised for a request the client got wrong, with the JSON-RPC error code to answer with.
  class Error < StandardError
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end

  def initialize(user:, recording_url:)
    @tools = Mcp::Tools.new(user:, recording_url:)
  end

  # Returns the response to a JSON-RPC message, or nil for a notification, which gets none.
  def handle(message)
    check(message)
    result = dispatch(message["method"], message["params"].is_a?(Hash) ? message["params"] : {})
    { jsonrpc: "2.0", id: message["id"], result: } unless notification?(message)
  rescue Error => error
    error_response((message["id"] if message.is_a?(Hash)), error.code, error.message) unless notification?(message)
  end

  def self.error_response(id, code, message)
    { jsonrpc: "2.0", id:, error: { code:, message: } }
  end

  private
    # A well-formed message without an id, which JSON-RPC never answers, even with an error.
    def notification?(message)
      message.is_a?(Hash) && message["method"].is_a?(String) && !message.key?("id")
    end

    def check(message)
      raise Error.new(INVALID_REQUEST, "Send one JSON-RPC 2.0 message per request.") unless message.is_a?(Hash) && message["jsonrpc"] == "2.0"
      raise Error.new(INVALID_REQUEST, "Missing method.") unless message["method"].is_a?(String)
    end

    def dispatch(method, params)
      case method
      when "initialize" then initialize_session(params)
      when "ping" then {}
      when "tools/list" then { tools: Mcp::Tools::DEFINITIONS }
      when "tools/call" then @tools.call(params["name"], params["arguments"].is_a?(Hash) ? params["arguments"] : {})
      when %r{\Anotifications/} then nil
      else raise Error.new(METHOD_NOT_FOUND, "Unknown method: #{method.truncate(100)}")
      end
    end

    def initialize_session(params)
      requested = params["protocolVersion"]
      {
        protocolVersion: requested.in?(PROTOCOL_VERSIONS) ? requested : PROTOCOL_VERSIONS.first,
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: "goldcrest", title: "Goldcrest", version: "1.0.0" },
        instructions: INSTRUCTIONS
      }
    end

    def error_response(...)
      self.class.error_response(...)
    end
end
