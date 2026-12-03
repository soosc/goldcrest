require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  test "only admins see the people page and the link to it" do
    sign_in_as users(:two)

    get users_path
    assert_response :not_found

    get recordings_path
    assert_select "a[href=?]", users_path, count: 0
  end

  test "non-admins can't add, change or remove people" do
    sign_in_as users(:two)

    assert_no_difference -> { User.count } do
      post users_path, params: { user: { email_address: "new@example.com" } }
      delete user_path(users(:one))
    end
    patch user_path(users(:two)), params: { user: { admin: true } }
    post user_setup_link_path(users(:one))

    assert_not users(:two).reload.admin?
    assert_response :not_found
  end

  test "lists everyone for an admin" do
    sign_in_as users(:one)

    get users_path

    assert_response :success
    assert_select "td", text: "two@example.com"
  end

  test "adds a person and shows their invite link once, never in the flash" do
    sign_in_as users(:one)

    post users_path, params: { user: { email_address: "new@example.com" } }

    assert_response :created
    link = response.parsed_body.at_css("pre.token").text
    assert_equal User.find_by!(email_address: "new@example.com"), User.find_by_token_for(:password_setup, link.split("/").last)
    assert_empty flash.to_h
  end

  test "shows what's wrong with a new person" do
    sign_in_as users(:one)

    assert_no_difference -> { User.count } do
      post users_path, params: { user: { email_address: "two@example.com" } }
    end

    assert_response :unprocessable_content
  end

  test "makes and unmakes admins" do
    sign_in_as users(:one)

    patch user_path(users(:two)), params: { user: { admin: true } }
    assert users(:two).reload.admin?

    patch user_path(users(:two)), params: { user: { admin: false } }
    assert_not users(:two).reload.admin?
    assert_redirected_to users_path
  end

  test "removes a person and their meetings" do
    sign_in_as users(:one)

    assert_difference -> { User.count }, -1 do
      delete user_path(users(:two))
    end

    assert_empty Recording.where(user_id: users(:two).id)
  end

  test "an admin can't change or remove themselves, or make their own setup link" do
    sign_in_as users(:one)

    delete user_path(users(:one))
    patch user_path(users(:one)), params: { user: { admin: false } }
    post user_setup_link_path(users(:one))

    assert users(:one).reload.admin?
    assert_redirected_to users_path
  end

  test "makes a password link for someone who forgot theirs" do
    sign_in_as users(:one)

    post user_setup_link_path(users(:two))

    assert_response :created
    assert_select "h1", text: /Password link/
  end
end
