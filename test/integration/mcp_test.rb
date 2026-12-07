require "test_helper"

class McpTest < ActionDispatch::IntegrationTest
  test "needs a valid API token" do
    post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "ping" }.to_json, headers: { "Content-Type" => "application/json" }

    assert_response :unauthorized
    assert_equal 'Bearer realm="Goldcrest", resource_metadata="http://www.example.com/.well-known/oauth-protected-resource/mcp"',
      response.headers["WWW-Authenticate"]
  end

  test "initializes with the version the client asks for, or the newest it knows" do
    result = rpc("initialize", protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" })
    assert_equal "2025-06-18", result["protocolVersion"]
    assert_equal({ "listChanged" => false }, result.dig("capabilities", "tools"))
    assert_equal "goldcrest", result.dig("serverInfo", "name")
    assert_predicate result["instructions"], :present?

    assert_equal Mcp::Server::PROTOCOL_VERSIONS.first, rpc("initialize", protocolVersion: "1999-01-01")["protocolVersion"]
  end

  test "answers a notification with no body, and a ping with nothing" do
    post mcp_path, params: { jsonrpc: "2.0", method: "notifications/initialized" }.to_json, headers: mcp_headers

    assert_response :accepted
    assert_empty response.body
    assert_equal({}, rpc("ping"))
  end

  test "lists read-only tools" do
    tools = rpc("tools/list")["tools"]

    assert_equal %w[ list_meetings search_meetings get_meeting get_transcript list_action_items ], tools.pluck("name")
    assert tools.all? { it.dig("annotations", "readOnlyHint") }
    assert tools.all? { it.dig("inputSchema", "type") == "object" }
  end

  test "lists only the user's meetings, and narrows them by date" do
    meetings = tool("list_meetings", limit: 50)["meetings"]
    assert_includes meetings.pluck("title"), "Weekly standup"
    assert_not_includes meetings.pluck("id"), recordings(:other_users).id
    assert_equal recording_url(recordings(:standup)), meetings.find { it["title"] == "Weekly standup" }["url"]

    titles = tool("list_meetings", after: "2026-11-30", before: "2026-12-01")["meetings"].pluck("title")
    assert_equal [ "Weekly standup" ], titles
  end

  test "searches the user's meetings, with links to the transcript passages that matched" do
    meeting = tool("search_meetings", query: "client friday")["meetings"].sole
    passage = meeting["matches"].find { it["field"] == "transcript" }

    assert_equal recordings(:standup).id, meeting["id"]
    assert_equal "#{recording_url(recordings(:standup))}#transcript_segment_#{transcript_segments(:standup_reply).id}", passage["url"]
    assert_not passage.key?("segment")
    assert_empty tool("search_meetings", query: "friday", before: "2026-11-01")["meetings"]
    assert_empty tool("search_meetings", query: "confidential")["meetings"]
  end

  test "reads part of a transcript, a page at a time" do
    result = tool("get_transcript", id: recordings(:standup).id, from: "0:10")
    assert_equal "[00:12] Others: Agreed, I'll write the desktop client by Friday.", result["transcript"]
    assert_nil result["next_from"]

    stub_const(Mcp::Tools, :TRANSCRIPT_PAGE, 1) do
      result = tool("get_transcript", id: recordings(:standup).id, to: "1:00")
      assert_equal [ "[00:00] You: Let's ship the upload endpoint this week.", "00:12" ], result.values_at("transcript", "next_from")
    end

    assert rpc("tools/call", name: "get_transcript", arguments: { id: recordings(:other_users).id })["isError"]
  end

  test "gets a meeting's notes, and its transcript only when asked" do
    meeting = tool("get_meeting", id: recordings(:standup).id)["meeting"]
    assert_equal [ "Ship the upload endpoint this week" ], meeting["decisions"]
    assert_equal({ "description" => "Write the desktop upload client", "owner" => "Priya", "due_on" => "2026-12-04", "done" => false, "at" => "00:12" },
      meeting["action_items"].sole)
    assert_equal recordings(:standup).enhanced_notes_text, meeting["notes"]
    assert_match(/\A# /, meeting["notes"])
    assert_not meeting.key?("transcript")

    transcript = tool("get_meeting", id: recordings(:standup).id, include_transcript: true).dig("meeting", "transcript")
    assert_equal "[00:00] You: Let's ship the upload endpoint this week.\n[00:12] Others: Agreed, I'll write the desktop client by Friday.", transcript

    recordings(:standup).update!(calendar_attendees: [ { "name" => "Sam", "current_user" => true }, { "name" => "Priya", "current_user" => false } ])
    meeting = tool("get_meeting", id: recordings(:standup).id, include_transcript: true)["meeting"]
    assert_equal %w[ Sam Priya ], meeting["attendees"]
    assert_match(/\A\[00:00\] Sam \(you\): .*\n\[00:12\] Priya \(invited\): /, meeting["transcript"])
  end

  test "another user's meeting isn't found" do
    result = rpc("tools/call", name: "get_meeting", arguments: { id: recordings(:other_users).id })

    assert result["isError"]
    assert_not_includes response.body, "confidential"
  end

  test "lists action items, open by default, filtered by owner" do
    action_items(:standup_client).update!(completed_at: nil)

    items = tool("list_action_items")["action_items"]
    assert_equal [ "Write the desktop upload client" ], items.pluck("description")
    assert_equal "Weekly standup", items.sole["meeting_title"]

    assert_equal 1, tool("list_action_items", owner: "pri")["action_items"].size
    assert_empty tool("list_action_items", owner: "sam")["action_items"]
    assert_empty tool("list_action_items", status: "done")["action_items"]

    action_items(:standup_client).update!(completed_at: Time.current)
    assert_empty tool("list_action_items")["action_items"]
    assert_equal [ true ], tool("list_action_items", status: "all")["action_items"].pluck("done")
  end

  test "bad arguments and unknown methods are JSON-RPC errors" do
    {
      [ "tools/call", { name: "nope" } ] => Mcp::Server::INVALID_PARAMS,
      [ "tools/call", { name: "search_meetings", arguments: { query: " " } } ] => Mcp::Server::INVALID_PARAMS,
      [ "tools/call", { name: "list_meetings", arguments: { after: "last week" } } ] => Mcp::Server::INVALID_PARAMS,
      [ "tools/call", { name: "list_action_items", arguments: { status: "late" } } ] => Mcp::Server::INVALID_PARAMS,
      [ "tools/call", { name: "get_meeting", arguments: { id: "abc" } } ] => Mcp::Server::INVALID_PARAMS,
      [ "tools/call", { name: "get_transcript", arguments: { id: recordings(:standup).id, from: "noon" } } ] => Mcp::Server::INVALID_PARAMS,
      [ "resources/list", {} ] => Mcp::Server::METHOD_NOT_FOUND
    }.each do |(method, params), code|
      post mcp_path, params: { jsonrpc: "2.0", id: 7, method:, params: }.to_json, headers: mcp_headers

      assert_response :success
      assert_equal [ 7, code ], [ response.parsed_body["id"], response.parsed_body.dig("error", "code") ], method
    end
  end

  test "turns away messages that aren't JSON-RPC" do
    post mcp_path, params: "not json", headers: mcp_headers
    assert_response :bad_request
    assert_equal Mcp::Server::PARSE_ERROR, response.parsed_body.dig("error", "code")

    post mcp_path, params: [ { jsonrpc: "2.0", id: 1, method: "ping" } ].to_json, headers: mcp_headers
    assert_equal Mcp::Server::INVALID_REQUEST, response.parsed_body.dig("error", "code")

    post mcp_path, params: { jsonrpc: "2.0", id: 1 }.to_json, headers: mcp_headers
    assert_equal Mcp::Server::INVALID_REQUEST, response.parsed_body.dig("error", "code")

    stub_const(McpController, :MAX_BODY, 10) do
      post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "ping" }.to_json, headers: mcp_headers
    end
    assert_response :content_too_large
  end

  test "turns away other sites' web pages and protocol versions it doesn't know" do
    post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "ping" }.to_json, headers: mcp_headers.merge("Origin" => "https://evil.example")
    assert_response :forbidden

    post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "ping" }.to_json, headers: mcp_headers.merge("Origin" => "http://www.example.com")
    assert_response :success

    post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "ping" }.to_json, headers: mcp_headers.merge("MCP-Protocol-Version" => "2099-01-01")
    assert_response :bad_request

    post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "ping" }.to_json, headers: mcp_headers.merge("MCP-Protocol-Version" => "2025-11-25")
    assert_response :success
  end

  test "has no streams or sessions" do
    get mcp_path, headers: mcp_headers
    assert_response :method_not_allowed
    assert_equal "POST", response.headers["Allow"]

    delete mcp_path, headers: mcp_headers
    assert_response :method_not_allowed
  end

  private
    def mcp_headers(user = :one)
      api_headers(user).merge("Content-Type" => "application/json", "Accept" => "application/json, text/event-stream")
    end

    def rpc(method, params = {})
      post mcp_path, params: { jsonrpc: "2.0", id: 1, method:, params: }.to_json, headers: mcp_headers

      assert_response :success
      assert_nil response.parsed_body["error"], response.body
      response.parsed_body["result"]
    end

    def tool(name, arguments = {})
      result = rpc("tools/call", name:, arguments:)

      assert_not result["isError"], result.to_s
      assert_equal result["structuredContent"], JSON.parse(result["content"].sole["text"])
      result["structuredContent"]
    end
end
