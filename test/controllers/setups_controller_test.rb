require "test_helper"

class SetupsControllerTest < ActionDispatch::IntegrationTest
  test "a new server sends people from sign-in to setup" do
    User.destroy_all

    get new_session_path

    assert_redirected_to new_setup_path
  end

  test "makes the first account and signs it in" do
    User.destroy_all

    post setup_path, params: { user: { email_address: "first@example.com", password: "a long password", password_confirmation: "a long password" } }

    assert_redirected_to root_path
    assert cookies[:session_id].present?
    assert_equal [ "first@example.com" ], User.pluck(:email_address)
  end

  test "shows what's wrong with the form" do
    User.destroy_all

    post setup_path, params: { user: { email_address: "first@example.com", password: "short", password_confirmation: "short" } }

    assert_response :unprocessable_content
    assert_equal 0, User.count
  end

  test "is closed once an account exists" do
    get new_setup_path
    assert_redirected_to new_session_path

    assert_no_difference -> { User.count } do
      post setup_path, params: { user: { email_address: "intruder@example.com", password: "a long password", password_confirmation: "a long password" } }
    end
    assert_redirected_to new_session_path
  end
end
