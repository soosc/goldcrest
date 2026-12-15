require "test_helper"

# An MCP client such as Claude connecting the way the MCP authorization spec describes: discovery from the 401,
# registration, the person's approval, tokens, MCP calls and refreshing.
class McpOauthTest < ActionDispatch::IntegrationTest
  test "an app discovers the server, registers, is approved, and reads meetings" do
    post mcp_path, params: ping, headers: json
    assert_response :unauthorized
    metadata_url = response.headers["WWW-Authenticate"][/resource_metadata="([^"]+)"/, 1]

    get metadata_url
    assert_equal "*", response.headers["Access-Control-Allow-Origin"]
    assert_equal({ "resource" => "http://www.example.com/mcp", "resource_name" => "Goldcrest", "authorization_servers" => [ "http://www.example.com" ],
      "bearer_methods_supported" => [ "header" ], "scopes_supported" => [ "meetings:read" ] }, response.parsed_body)

    get "/.well-known/oauth-authorization-server"
    server = response.parsed_body
    assert_equal [ "http://www.example.com", [ "S256" ], [ "none" ] ], server.values_at("issuer", "code_challenge_methods_supported", "token_endpoint_auth_methods_supported")

    post server["registration_endpoint"], params: { client_name: "Claude", redirect_uris: [ OauthTestHelper::CLAUDE_CALLBACK ],
      grant_types: %w[ authorization_code refresh_token ], token_endpoint_auth_method: "none", logo_uri: "https://claude.example/logo.png" }.to_json, headers: json
    assert_response :created
    client_id = response.parsed_body["client_id"]
    assert_equal [ "Claude", "none", [ OauthTestHelper::CLAUDE_CALLBACK ] ], response.parsed_body.values_at("client_name", "token_endpoint_auth_method", "redirect_uris")

    verifier, challenge = pkce_pair
    authorize = { response_type: "code", client_id:, redirect_uri: OauthTestHelper::CLAUDE_CALLBACK, code_challenge: challenge,
      code_challenge_method: "S256", state: "xyz", resource: "http://www.example.com/mcp", scope: "meetings:read" }
    get "/oauth/authorize", params: authorize
    assert_redirected_to new_session_path
    sign_in_as users(:one)
    get "/oauth/authorize", params: authorize
    assert_select "h1", "Connect Claude?"
    assert_select "strong", "claude.example"

    post "/oauth/authorize", params: authorize.merge(decision: "allow")
    answer = Rack::Utils.parse_query(URI.parse(response.location).query)
    assert response.location.start_with?(OauthTestHelper::CLAUDE_CALLBACK)
    assert_equal [ "xyz", "http://www.example.com" ], answer.values_at("state", "iss")

    post server["token_endpoint"], params: { grant_type: "authorization_code", code: answer["code"], client_id:,
      redirect_uri: OauthTestHelper::CLAUDE_CALLBACK, code_verifier: verifier, resource: "http://www.example.com/mcp" }
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    tokens = response.parsed_body

    post mcp_path, params: ping, headers: json.merge("Authorization" => "Bearer #{tokens["access_token"]}")
    assert_response :success
    get api_v1_recordings_path, headers: { "Authorization" => "Bearer #{tokens["access_token"]}" }
    assert_response :unauthorized, "OAuth tokens are only for MCP"

    post server["token_endpoint"], params: { grant_type: "refresh_token", refresh_token: tokens["refresh_token"], client_id: }
    assert_response :success
    renewed = response.parsed_body
    post mcp_path, params: ping, headers: json.merge("Authorization" => "Bearer #{renewed["access_token"]}")
    assert_response :success

    post server["revocation_endpoint"], params: { token: renewed["refresh_token"], client_id: }
    assert_response :success
    assert_empty users(:one).oauth_grants
    post mcp_path, params: ping, headers: json.merge("Authorization" => "Bearer #{renewed["access_token"]}")
    assert_response :unauthorized
  end

  test "an app that publishes its details connects without registering" do
    sign_in_as users(:one)
    url = OauthTestHelper::METADATA_URL
    verifier, challenge = pkce_pair
    callback = "http://localhost:51234/callback"
    request = { response_type: "code", client_id: url, redirect_uri: callback, code_challenge: challenge, code_challenge_method: "S256" }

    get "/.well-known/oauth-authorization-server"
    assert response.parsed_body["client_id_metadata_document_supported"]

    with_client_metadata(client_metadata) do |requests|
      get "/oauth/authorize", params: request
      assert_select "h1", "Connect Claude Code?"
      assert_select "strong", "claude.example"
      assert_select "strong", "localhost"
      assert_select ".errors", /program on your own computer/

      post "/oauth/authorize", params: request.merge(decision: "allow")
      post "/oauth/token", params: { grant_type: "authorization_code", code: answer["code"], client_id: url, redirect_uri: callback, code_verifier: verifier }
      assert_response :success
      assert_equal [ url ], requests
    end
    get api_tokens_path
    assert_select "table.tokens td", text: /Claude Code\s+claude\.example/
  end

  test "only reads an app's details for someone who's signed in" do
    with_client_metadata(client_metadata) do |requests|
      get "/oauth/authorize", params: { client_id: OauthTestHelper::METADATA_URL }
      assert_redirected_to new_session_path
      post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: "x", client_id: OauthTestHelper::METADATA_URL }
      assert_equal "invalid_client", response.parsed_body["error"]
      post "/oauth/revoke", params: { token: "x", client_id: OauthTestHelper::METADATA_URL }
      assert_response :unauthorized
      assert_empty requests
    end
  end

  test "explains when an app's details can't be read, and sends the person nowhere" do
    sign_in_as users(:one)
    with_client_metadata(PublicFetch::Error.new("HTTP 404")) do
      get "/oauth/authorize", params: { client_id: OauthTestHelper::METADATA_URL, redirect_uri: "https://evil.example/cb" }
    end
    assert_response :bad_request
    assert_select "p", /couldn’t read the app’s details from claude\.example/
    assert_select "a", "Back to your meetings"
    assert_empty OauthClient.where(client_id: OauthTestHelper::METADATA_URL)
  end

  test "an answer goes where the page said, or nowhere if the app's address changed since" do
    sign_in_as users(:one)
    request = { response_type: "code", client_id: OauthTestHelper::METADATA_URL, code_challenge: pkce_pair.last, code_challenge_method: "S256" }
    with_client_metadata(client_metadata(redirect_uris: [ "https://claude.example/old" ])) { get "/oauth/authorize", params: request }
    form = css_select("form[action='/oauth/authorize'] input[type=hidden]").to_h { [ it["name"], it["value"] ] }
    assert_equal "https://claude.example/old", form["redirect_uri"]

    travel 10.minutes do
      with_client_metadata(client_metadata(redirect_uris: [ "https://claude.example/new" ])) { post "/oauth/authorize", params: form.merge(decision: "allow") }
    end
    assert_response :bad_request
    assert_empty OauthAuthorizationCode.all
  end

  test "sends a refusal back to the app, and explains bad requests on the page" do
    sign_in_as users(:one)
    client = register_oauth_client
    _, challenge = pkce_pair
    request = { response_type: "code", client_id: client.client_id, code_challenge: challenge, code_challenge_method: "S256", state: "s" }

    post "/oauth/authorize", params: request.merge(decision: "deny")
    assert_equal [ "access_denied", "s" ], answer.values_at("error", "state")
    assert_empty OauthAuthorizationCode.all

    # Anyone can register an app, so problems stay on this page rather than redirecting before the person chooses to.
    { { code_challenge_method: "plain" } => "invalid_request", { code_challenge: "" } => "invalid_request",
      { response_type: "token" } => "unsupported_response_type", { resource: "https://elsewhere.example/mcp" } => "invalid_target",
      { state: "s" * 2_001 } => "invalid_request" }.each do |change, error|
      get "/oauth/authorize", params: request.merge(change)
      assert_response :bad_request
      back = css_select("a").find { it.text == "Go back to claude.example" }
      assert_equal error, Rack::Utils.parse_query(URI.parse(back["href"]).query)["error"], change.inspect
    end
  end

  test "explains when there's no app to send the person back to" do
    sign_in_as users(:one)
    client = register_oauth_client(redirect_uris: [ OauthTestHelper::CLAUDE_CALLBACK, "https://claude.example/other" ])

    get "/oauth/authorize", params: { client_id: "goldcrest_client_unknown" }
    assert_response :bad_request
    assert_select "p", /isn’t registered/
    assert_select "a", "Back to your meetings"

    get "/oauth/authorize", params: { client_id: client.client_id, redirect_uri: "https://evil.example/cb" }
    assert_response :bad_request
    assert_select "p", /didn’t register/

    # The answer is checked again, since the form carries the address back.
    _, challenge = pkce_pair
    %w[ allow deny ].each do |decision|
      post "/oauth/authorize", params: { response_type: "code", client_id: client.client_id, redirect_uri: "https://evil.example/cb",
        code_challenge: challenge, code_challenge_method: "S256", decision: }
      assert_response :bad_request
      assert_nil response.location
    end
    assert_empty OauthAuthorizationCode.all

    get "/oauth/authorize", params: { client_id: client.client_id }
    assert_response :bad_request, "an app with several addresses has to say which"
  end

  test "won't approve past the limit on connected apps" do
    sign_in_as users(:one)
    connect_oauth_app(users(:one))
    client = register_oauth_client(name: "Second")
    _, challenge = pkce_pair
    request = { response_type: "code", client_id: client.client_id, code_challenge: challenge, code_challenge_method: "S256" }

    stub_const(OauthGrant, :MAX_PER_USER, 1) do
      get "/oauth/authorize", params: request
      assert_select ".errors", /1 connected apps already/
      assert_select "button", text: "Allow", count: 0

      post "/oauth/authorize", params: request.merge(decision: "allow")
      assert_response :unprocessable_content
      assert_empty OauthAuthorizationCode.all
    end
  end

  test "registration turns away unsafe addresses and unsupported grants" do
    post "/oauth/register", params: { redirect_uris: [ "javascript:alert(1)" ] }.to_json, headers: json
    assert_equal [ 400, "invalid_redirect_uri" ], [ response.status, response.parsed_body["error"] ]

    post "/oauth/register", params: { redirect_uris: [ OauthTestHelper::CLAUDE_CALLBACK ], grant_types: [ "client_credentials" ] }.to_json, headers: json
    assert_equal "invalid_client_metadata", response.parsed_body["error"]

    post "/oauth/register", params: { redirect_uris: [ OauthTestHelper::CLAUDE_CALLBACK ] }.to_json, headers: json
    assert_equal "An unnamed app", response.parsed_body["client_name"]
  end

  test "the token endpoint explains what's wrong in OAuth's terms" do
    client = register_oauth_client
    tokens = connect_oauth_app(users(:one), client)

    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: tokens[:refresh_token] }
    assert_equal [ 401, "invalid_client" ], [ response.status, response.parsed_body["error"] ]

    post "/oauth/token", params: { grant_type: "password", client_id: client.client_id }
    assert_equal "unsupported_grant_type", response.parsed_body["error"]

    post "/oauth/token", params: { grant_type: "authorization_code", code: "nope", code_verifier: "x" * 43, client_id: client.client_id }
    assert_equal "invalid_grant", response.parsed_body["error"]

    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: tokens[:refresh_token], client_id: client.client_id, resource: "https://elsewhere.example" }
    assert_equal "invalid_target", response.parsed_body["error"]

    # HTTP Basic carries the client_id for apps that send it that way.
    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: tokens[:refresh_token] },
      headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials(client.client_id, "") }
    assert_response :success
  end

  test "revocation only ends the app's own tokens" do
    claude = register_oauth_client
    tokens = connect_oauth_app(users(:one), claude)
    other = register_oauth_client(name: "Other")

    post "/oauth/revoke", params: { token: tokens[:access_token], client_id: other.client_id }
    assert_response :success
    assert ApiToken.authenticate(tokens[:access_token], oauth: true)

    post "/oauth/revoke", params: { token: tokens[:access_token], client_id: claude.client_id }
    assert_nil ApiToken.authenticate(tokens[:access_token], oauth: true)
    assert users(:one).oauth_grants.exists?, "revoking an access token leaves the grant"

    post "/oauth/revoke", params: { token: tokens[:refresh_token] }
    assert_response :unauthorized
  end

  test "answers browsers asking whether other sites may call it" do
    process :options, "/oauth/token"
    assert_response :no_content
    assert_equal "*", response.headers["Access-Control-Allow-Origin"]
    process :options, "/.well-known/oauth-authorization-server"
    assert_response :no_content
  end

  test "lists connected apps apart from personal tokens, and disconnects only your own" do
    connect_oauth_app(users(:one))
    other = connect_oauth_app(users(:two), register_oauth_client(name: "Theirs"))
    sign_in_as users(:one)

    get api_tokens_path
    assert_select "table.tokens td", text: "Claude"
    assert_select "table.tokens td", text: "Theirs", count: 0
    assert_select "table.tokens td", text: "Work laptop"

    delete connected_app_path(users(:two).oauth_grants.sole)
    assert_response :not_found
    assert ApiToken.authenticate(other[:access_token], oauth: true)
    access = users(:one).api_tokens.where.not(oauth_grant_id: nil).sole
    delete api_token_path(access)
    assert_response :not_found, "app tokens are disconnected as an app, not revoked as tokens"

    delete connected_app_path(users(:one).oauth_grants.sole)
    assert_redirected_to api_tokens_path
    assert_empty users(:one).oauth_grants
  end

  private
    def json
      { "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream" }
    end

    def ping
      { jsonrpc: "2.0", id: 1, method: "ping" }.to_json
    end

    def answer
      assert_response :see_other
      Rack::Utils.parse_query(URI.parse(response.location).query)
    end
end
