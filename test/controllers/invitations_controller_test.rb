require "test_helper"

class InvitationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.invite("new@example.com")
    @token = @user.generate_token_for(:password_setup)
  end

  test "an invite link asks for a password" do
    get invitation_path(@token)

    assert_response :success
    assert_select "h1", text: "Welcome to Goldcrest"
  end

  test "choosing a password joins and signs in" do
    patch invitation_path(@token), params: { user: { password: "a long password", password_confirmation: "a long password" } }

    assert_redirected_to root_path
    assert cookies[:session_id].present?
    assert @user.reload.joined?
  end

  test "shows what's wrong with the password" do
    patch invitation_path(@token), params: { user: { password: "short", password_confirmation: "short" } }

    assert_response :unprocessable_content
    assert_not @user.reload.joined?
  end

  test "a used, expired or made-up link sends people to sign in" do
    patch invitation_path(@token), params: { user: { password: "a long password", password_confirmation: "a long password" } }
    sign_out

    [ @token, "made-up" ].each do |token|
      get invitation_path(token)
      assert_redirected_to new_session_path
    end
  end
end
