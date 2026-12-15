require "test_helper"

class OauthClientMetadataTest < ActiveSupport::TestCase
  URL = OauthTestHelper::METADATA_URL

  test "reads an app's name and redirect addresses" do
    with_client_metadata(client_metadata) do
      metadata = OauthClientMetadata.fetch(URL)
      assert_equal [ "Claude Code", [ "http://localhost/callback" ] ], [ metadata.name, metadata.redirect_uris ]
    end
  end

  test "takes apps that can connect without a key, whatever else they support" do
    # ChatGPT's document prefers a key but also lists none, and some list grants Goldcrest doesn't have.
    [ { token_endpoint_auth_method: "private_key_jwt", token_endpoint_auth_methods_supported: %w[ none private_key_jwt ] },
      { grant_types: %w[ authorization_code refresh_token urn:ietf:params:oauth:grant-type:device_code ] },
      { token_endpoint_auth_method: nil, grant_types: "authorization_code" } ].each do |changes|
      with_client_metadata(client_metadata(**changes)) { assert_equal "Claude Code", OauthClientMetadata.fetch(URL).name }
    end
  end

  test "explains documents it can't use" do
    { "not json" => /isn’t JSON/, "[]" => /isn’t a JSON object/, "{\"a\":\"\xFF\"}" => /isn’t a JSON object/,
      client_metadata(client_id: "#{URL}/") => /different client_id/,
      client_metadata(client_name: " ") => /no client_name/, client_metadata(client_name: { "a" => 1 }) => /no client_name/,
      client_metadata(redirect_uris: "http://localhost/callback") => /no list of redirect_uris/,
      client_metadata(token_endpoint_auth_method: "private_key_jwt") => /needs a secret or key/,
      client_metadata(client_secret: "s") => /needs a secret or key/,
      client_metadata(grant_types: [ "client_credentials" ]) => /authorization_code grant/ }.each do |document, message|
      with_client_metadata(document) do
        assert_match message, assert_raises(OauthClientMetadata::Error) { OauthClientMetadata.fetch(URL) }.message
      end
    end
  end

  test "doesn't say why a site couldn't be reached" do
    with_client_metadata(PublicFetch::Error.new("no public address")) do
      message = assert_raises(OauthClientMetadata::Error) { OauthClientMetadata.fetch(URL) }.message
      assert_match(/couldn’t read the app’s details from claude\.example/, message)
      assert_no_match(/public address/, message)
    end
  end

  test "only reads https addresses with a plain path" do
    assert OauthClientMetadata.valid_url?("https://claude.example/client.json")
    [ "https://claude.example", "http://claude.example/a", "https://claude.example/a#b", "https://me@claude.example/a", "https://claude.example/a/../b",
      "https://claude.example/./a", "https:///a", "https://claude.example/a b", "https://claude.example/#{"a" * 1_000}" ].each do |url|
      assert_not OauthClientMetadata.valid_url?(url), url
      with_client_metadata(client_metadata) { |requests| assert_raises(OauthClientMetadata::Error) { OauthClientMetadata.fetch(url) } && assert_empty(requests) }
    end
  end

  test "keeps a document as long as it asks, within limits" do
    freeze_time do
      { "public, max-age=600" => 10.minutes, "max-age=5" => 5.minutes, "max-age=999999" => 1.hour, "" => 5.minutes, "no-store, max-age=600" => 5.minutes }.each do |cache_control, lifetime|
        with_client_metadata(client_metadata, cache_control:) { assert_equal lifetime.from_now, OauthClientMetadata.fetch(URL).expires_at, cache_control }
      end
    end
  end
end
