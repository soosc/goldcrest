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

  test "reads an app's details from its client_id, and again once they're stale" do
    url = OauthTestHelper::METADATA_URL
    client = with_client_metadata(client_metadata, cache_control: "max-age=600") do |requests|
      OauthClient.identify(url)
      OauthClient.identify(url).tap { assert_equal [ url ], requests }
    end
    assert_equal [ url, "Claude Code", "claude.example" ], [ client.client_id, client.name, client.publisher ]
    assert client.redirect_uri?("http://localhost:51234/callback")

    travel 11.minutes do
      with_client_metadata(client_metadata(client_name: "Renamed", redirect_uris: [ "https://claude.example/new" ])) do
        assert_equal client, OauthClient.identify(url)
      end
      assert_equal [ "Renamed", [ "https://claude.example/new" ] ], client.reload.values_at(:name, :redirect_uris)
    end

    travel 1.hour do
      with_client_metadata(client_metadata(redirect_uris: [ "javascript:alert(1)" ])) do
        assert_match(/must be https/, assert_raises(OauthClientMetadata::Error) { OauthClient.identify(url) }.message)
      end
      assert_equal [ "https://claude.example/new" ], client.reload.redirect_uris
    end
  end

  test "never makes a request for an app that registered" do
    client = register_oauth_client
    with_client_metadata(client_metadata) do |requests|
      assert_equal client, OauthClient.identify(client.client_id)
      assert_nil OauthClient.identify("http://claude.example/client.json")
      assert_empty requests
    end
    assert_nil client.publisher
  end

  test "keeps an app someone else saved at the same moment" do
    with_client_metadata(client_metadata) do
      other = nil
      fetch = OauthClientMetadata.fetcher.method(:get)
      OauthClientMetadata.fetcher.define_singleton_method(:get) do |url, max_bytes:|
        other = OauthClient.create!(client_id: url, name: "Claude Code", redirect_uris: [ "http://localhost/callback" ], metadata_expires_at: 5.minutes.from_now)
        fetch.call(url, max_bytes:)
      end
      found = OauthClient.identify(OauthTestHelper::METADATA_URL)
      assert_equal other, found
    end
  end

  test "clears out registrations nobody approved after a day" do
    unused = register_oauth_client(name: "Unused")
    approved = register_oauth_client(name: "Approved")
    connect_oauth_app(users(:one), approved)
    fresh = register_oauth_client(name: "Fresh")
    [ unused, approved ].each { it.update!(updated_at: 2.days.ago) }
    _, challenge = pkce_pair
    OauthAuthorizationCode.issue(user: users(:one), oauth_client: unused, code_challenge: challenge, redirect_uri: OauthTestHelper::CLAUDE_CALLBACK)

    OauthClient.prune_unused

    assert_equal [ approved, fresh ].sort, OauthClient.where(id: [ unused, approved, fresh ]).sort
  end
end
