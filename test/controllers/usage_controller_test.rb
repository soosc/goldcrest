require "test_helper"

class UsageControllerTest < ActionDispatch::IntegrationTest
  test "usage is available only to admins" do
    sign_in_as users(:two)
    get usage_path
    assert_response :not_found
  end

  test "shows aggregated recent usage without exposing meeting content" do
    travel_to Time.utc(2026, 12, 4, 10) do
      recordings(:standup).update!(created_at: Time.current)
      recordings(:pending).update!(created_at: 1.day.ago, transcribed_on: "desktop")
      recordings(:other_users).update!(created_at: 1.day.ago)
      recordings(:broken).update!(created_at: 30.days.ago)
      sign_in_as users(:one)

      get usage_path

      assert_response :success
      assert_equal [ "3", "2", "2", "0", "2", "1" ], css_select("dd").map(&:text)
      assert_select "tbody tr", 30
      assert_select "tbody tr:nth-child(2) td", "2"
      assert_not_includes response.body, "private interview"
      assert_not_includes response.body, "confidential"
    end
  end
end
