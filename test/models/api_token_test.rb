require "test_helper"

class ApiTokenTest < ActiveSupport::TestCase
  test "makes a prefixed token and stores only its digest" do
    token = users(:one).api_tokens.create!(name: "Laptop")

    assert token.plaintext.start_with?(ApiToken::PREFIX)
    assert_equal ApiToken.digest(token.plaintext), token.token_digest
    assert_not_includes token.attributes.values.map(&:to_s), token.plaintext
  end

  test "authenticates with the token and records its use" do
    token = ApiToken.authenticate(ApiTokenTestHelper::TOKENS[:one])

    assert_equal api_tokens(:one), token
    assert_not_nil token.reload.last_used_at
  end

  test "rejects an unknown or blank token" do
    assert_nil ApiToken.authenticate("goldcrest_not_a_real_token")
    assert_nil ApiToken.authenticate("")
    assert_nil ApiToken.authenticate(nil)
  end

  test "caps how many tokens a user can have" do
    user = users(:one)
    (ApiToken::MAX_PER_USER - user.api_tokens.count).times { |index| user.api_tokens.create!(name: "Token #{index}") }

    token = user.api_tokens.create(name: "One too many")

    assert_not token.persisted?
    assert_predicate token.errors[:base], :any?
  end

  test "requires a name of reasonable length" do
    assert_not users(:one).api_tokens.new(name: " ").valid?
    assert_not users(:one).api_tokens.new(name: "x" * 101).valid?
  end
end
