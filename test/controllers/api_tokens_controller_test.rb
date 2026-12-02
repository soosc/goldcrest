require "test_helper"

class ApiTokensControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:one) }

  test "lists only your tokens" do
    get api_tokens_path

    assert_select "form[data-turbo=false]"

    assert_response :success
    assert_select "td", text: api_tokens(:one).name
    assert_select "td", text: api_tokens(:two).name, count: 0
  end

  test "shows a new token once, on the page, and never in the flash" do
    post api_tokens_path, params: { api_token: { name: "New laptop" } }

    assert_response :created
    token = response.parsed_body.at_css("pre.token").text
    assert_equal users(:one).api_tokens.find_by!(name: "New laptop"), ApiToken.authenticate(token)
    assert_empty flash.to_h

    get api_tokens_path
    assert_not_includes response.body, token
  end

  test "revokes a token" do
    assert_difference -> { ApiToken.count }, -1 do
      delete api_token_path(api_tokens(:one))
    end

    assert_redirected_to api_tokens_path
  end

  test "can't revoke another user's token" do
    assert_no_difference -> { ApiToken.count } do
      delete api_token_path(api_tokens(:two))
    end

    assert_response :not_found
  end
end
