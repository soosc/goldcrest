require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "downcases and strips email_address" do
    user = User.new(email_address: " DOWNCASED@EXAMPLE.COM ")
    assert_equal("downcased@example.com", user.email_address)
  end

  test "requires a real email address and a long enough password" do
    user = User.new(email_address: "not an email", password: "short")

    assert_not user.valid?
    assert_includes user.errors[:email_address], "must be an email address"
    assert user.errors.of_kind?(:password, :too_short)
  end

  test "create_first makes the first account" do
    User.destroy_all

    user = User.create_first(email_address: "first@example.com", password: "a long password", password_confirmation: "a long password")

    assert user.persisted?
    assert user.admin?
    assert user.joined?
  end

  test "create_first refuses once an account exists" do
    assert_no_difference -> { User.count } do
      user = User.create_first(email_address: "second@example.com", password: "a long password", password_confirmation: "a long password")
      assert_not user.persisted?
      assert_predicate user.errors[:base], :any?
    end
  end

  test "destroying a user removes their recordings and tokens" do
    users(:one).destroy!

    assert_empty Recording.where(user_id: users(:one).id)
    assert_empty ApiToken.where(user_id: users(:one).id)
  end

  test "invite adds a member who hasn't joined and whose password nobody knows" do
    user = User.invite("new@example.com")

    assert user.persisted?
    assert_not user.admin?
    assert_not user.joined?
    assert_nil User.authenticate_by(email_address: "new@example.com", password: "password")
  end

  test "invite refuses a duplicate address and stops at the cap" do
    assert_not User.invite("ONE@example.com").persisted?

    stub_const(User, :MAX_USERS, User.count) do
      user = User.invite("new@example.com")
      assert_not user.persisted?
      assert_match "Remove someone first", user.errors.full_messages.to_sentence
    end
  end

  test "a setup link lets someone choose a password once, and joins them" do
    user = User.invite("new@example.com")
    token = user.generate_token_for(:password_setup)

    found = User.find_by_token_for(:password_setup, token)
    assert found.choose_password(password: "a long password", password_confirmation: "a long password")

    assert found.reload.joined?
    assert_equal found, User.authenticate_by(email_address: "new@example.com", password: "a long password")
    assert_nil User.find_by_token_for(:password_setup, token)
  end

  test "choosing a new password signs out everywhere else and keeps the join date" do
    user = users(:two)
    user.sessions.create!
    joined_at = user.joined_at

    assert user.choose_password(password: "a long password", password_confirmation: "a long password")

    assert_empty user.sessions.reload
    assert_equal joined_at, user.reload.joined_at
  end

  test "a setup link expires" do
    token = users(:two).generate_token_for(:password_setup)

    travel User::SETUP_LINK_LIFETIME + 1.minute do
      assert_nil User.find_by_token_for(:password_setup, token)
    end
  end

  test "never loses its last admin" do
    admin = users(:one)

    assert_not admin.change_role(admin: false)
    assert_not admin.remove
    assert admin.reload.admin?

    assert users(:two).change_role(admin: true)
    assert admin.change_role(admin: false)
    assert_not users(:two).remove
  end

  test "the default template has to be one the person can use" do
    user = users(:one)

    assert user.update(default_template_key: note_templates(:sales).key)
    assert_equal note_templates(:sales), user.default_template
    assert_not user.update(default_template_key: note_templates(:two_private).key)
    assert user.update(default_template_key: nil)
    assert_nil user.default_template
  end
end
