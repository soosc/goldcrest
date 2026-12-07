require "test_helper"

class OauthClientTest < ActiveSupport::TestCase
  test "takes https addresses, http on this computer and apps' own schemes" do
    %w[ https://claude.example/callback http://localhost:6274/callback http://127.0.0.1/cb http://[::1]:9000/cb cursor://anysphere.cursor/oauth ].each do |uri|
      assert OauthClient.safe_redirect_uri?(uri), uri
    end
    [ "http://claude.example/callback", "javascript:alert(1)", "data:text/html,hi", "https://claude.example/cb#frag",
      "https://user:pass@claude.example/cb", "/relative", "https://", "https://claude.example/#{"a" * 2_000}", "not a uri" ].each do |uri|
      assert_not OauthClient.safe_redirect_uri?(uri), uri
    end
  end

  test "needs one to ten safe redirect addresses, and cuts a long name to fit" do
    assert_not OauthClient.new(name: "App", redirect_uris: []).valid?
    assert_not OauthClient.new(name: "App", redirect_uris: [ "https://a.example" ] * 11).valid?
    assert_not OauthClient.new(name: "App", redirect_uris: [ "javascript:alert(1)" ]).valid?
    assert_not OauthClient.new(name: "App", redirect_uris: [ { "uri" => "https://a.example" } ]).valid?

    client = register_oauth_client(name: "  Claude\n#{"x" * 200}")
    assert_equal 100, client.name.length
    assert_match(/\Agoldcrest_client_\w{24}\z/, client.client_id)
  end

  test "matches registered redirect addresses, and loopback ones on any port" do
    client = register_oauth_client(redirect_uris: [ "https://claude.example/cb", "http://127.0.0.1:3000/cb?x=1" ])

    assert client.redirect_uri?("https://claude.example/cb")
    assert client.redirect_uri?("http://127.0.0.1:51234/cb?x=1")
    assert_not client.redirect_uri?("https://claude.example/cb/other")
    assert_not client.redirect_uri?("http://127.0.0.1:51234/other?x=1")
    assert_not client.redirect_uri?("http://localhost:3000/cb?x=1")
    assert_not client.redirect_uri?("%%%")
    assert_equal "claude.example", client.redirect_destination("https://claude.example/cb")
    assert_equal "the cursor app", client.redirect_destination("cursor://anysphere.cursor/oauth")
  end

  test "clears out registrations nobody approved after a day" do
    unused = register_oauth_client(name: "Unused")
    approved = register_oauth_client(name: "Approved")
    connect_oauth_app(users(:one), approved)
    fresh = register_oauth_client(name: "Fresh")
    [ unused, approved ].each { it.update!(created_at: 2.days.ago) }
    _, challenge = pkce_pair
    OauthAuthorizationCode.issue(user: users(:one), oauth_client: unused, code_challenge: challenge, redirect_uri: OauthTestHelper::CLAUDE_CALLBACK)

    OauthClient.prune_unused

    assert_equal [ approved, fresh ].sort, OauthClient.where(id: [ unused, approved, fresh ]).sort
  end
end
