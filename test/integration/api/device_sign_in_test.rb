require "test_helper"

class Api::DeviceSignInTest < ActionDispatch::IntegrationTest
  test "the desktop app signs in through the browser and collects its token once" do
    post api_v1_device_authorizations_path, params: { client_name: "Goldcrest on Sam's Mac" }, headers: json
    assert_response :created
    started = response.parsed_body
    assert_equal DeviceAuthorization::POLL_INTERVAL.to_i, started["interval"]
    assert_equal device_approval_url(code: started["user_code"]), started["verification_url_complete"]

    post api_v1_device_token_path, params: { device_code: started["device_code"] }, headers: json
    assert_response :accepted
    assert_equal "pending", response.parsed_body["status"]

    sign_in_as users(:two)
    post device_approval_path, params: { code: started["user_code"] }
    assert_redirected_to device_approval_path

    post api_v1_device_token_path, params: { device_code: started["device_code"] }, headers: json
    assert_response :created
    assert_equal "two@example.com", response.parsed_body["email_address"]
    get api_v1_account_path, headers: json.merge("Authorization" => "Bearer #{response.parsed_body["api_token"]}")
    assert_equal "two@example.com", response.parsed_body["email_address"]

    post api_v1_device_token_path, params: { device_code: started["device_code"] }, headers: json
    assert_response :gone
  end

  test "a turned-down sign-in tells the app" do
    authorization = DeviceAuthorization.start(client_name: "Mac")
    sign_in_as users(:one)

    delete device_approval_path, params: { code: authorization.display_code }

    post api_v1_device_token_path, params: { device_code: authorization.device_code }, headers: json
    assert_response :forbidden
  end

  test "an unknown or expired device code is turned away" do
    post api_v1_device_token_path, params: { device_code: "made-up" }, headers: json
    assert_response :not_found

    authorization = DeviceAuthorization.start(client_name: "Mac")
    travel DeviceAuthorization::LIFETIME + 1.second do
      post api_v1_device_token_path, params: { device_code: authorization.device_code }, headers: json
      assert_response :gone
    end
  end

  test "an account at its token limit hears why" do
    authorization = DeviceAuthorization.start(client_name: "Mac")
    authorization.approve(users(:one))

    stub_const(ApiToken, :MAX_PER_USER, users(:one).api_tokens.count) do
      post api_v1_device_token_path, params: { device_code: authorization.device_code }, headers: json
    end

    assert_response :conflict
    assert_includes response.parsed_body["details"].join, "API tokens"
  end

  private
    def json
      { "Accept" => "application/json" }
    end
end
