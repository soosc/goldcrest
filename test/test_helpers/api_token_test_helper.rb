module ApiTokenTestHelper
  TOKENS = { one: "goldcrest_test_token_for_user_one", two: "goldcrest_test_token_for_user_two" }.freeze

  def api_headers(user_fixture = :one)
    { "Authorization" => "Bearer #{TOKENS.fetch(user_fixture)}", "Accept" => "application/json" }
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) do
  include ApiTokenTestHelper
end
