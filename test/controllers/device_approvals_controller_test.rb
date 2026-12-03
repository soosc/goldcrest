require "test_helper"

class DeviceApprovalsControllerTest < ActionDispatch::IntegrationTest
  setup { @authorization = DeviceAuthorization.start(client_name: "Goldcrest on Sam's Mac") }

  test "sends people to sign in first, then back to the code" do
    get device_approval_path(code: @authorization.display_code)

    assert_redirected_to new_session_path
    post session_path, params: { email_address: "one@example.com", password: "password" }
    assert_redirected_to device_approval_url(code: @authorization.display_code)
  end

  test "shows the app and its code to approve" do
    sign_in_as users(:one)

    get device_approval_path(code: @authorization.display_code.downcase)

    assert_response :success
    assert_select ".user-code", text: @authorization.display_code
    assert_select "strong", text: "Goldcrest on Sam's Mac"
  end

  test "approving connects the app to the signed-in account" do
    sign_in_as users(:one)

    post device_approval_path, params: { code: @authorization.display_code }

    assert_equal [ :approved, users(:one) ], [ @authorization.reload.state, @authorization.user ]
  end

  test "asks for a code, and says when one is wrong or used up" do
    sign_in_as users(:one)

    get device_approval_path
    assert_select "input[name=code]"

    get device_approval_path(code: "ZZZZ-ZZZZ")
    assert_select ".flash.alert", text: /expired or doesn't exist/

    post device_approval_path, params: { code: "ZZZZ-ZZZZ" }
    assert_redirected_to device_approval_path

    @authorization.deny
    post device_approval_path, params: { code: @authorization.display_code }
    assert_equal :denied, @authorization.reload.state
    assert_equal "That code has expired. Start signing in again from the desktop app.", flash[:alert]
  end
end
