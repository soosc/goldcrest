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
end
