require "test_helper"

class Api::MeetingBriefsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 12, 4, 12)
  end

  test "requires an API token" do
    post api_v1_meeting_brief_path, params: { title: "Weekly standup" }, as: :json

    assert_response :unauthorized
  end

  test "finds recent finished meetings with matching guests and open action items" do
    standup = recordings(:standup)
    priya = [ { "name" => "Priya", "current_user" => false } ]
    standup.update!(calendar_attendees: priya)
    standup.action_items.create!(position: 2, description: "Already done", completed_at: Time.current)
    recordings(:other_users).update!(calendar_attendees: priya, started_at: standup.started_at)
    recordings(:pending).update!(calendar_attendees: priya, started_at: standup.started_at)
    recordings(:broken).update!(status: "ready", calendar_attendees: priya, started_at: 91.days.ago)
    headers = api_headers

    post api_v1_meeting_brief_path, params: { title: "Project review", attendee_names: [ " priya " ] }, headers:, as: :json

    assert_response :success
    meeting = response.parsed_body.fetch("meetings").sole
    assert_equal standup.id, meeting["id"]
    assert_includes meeting["summary"], "upload endpoint"
    assert_equal 1, meeting.fetch("open_actions").size
    assert_not_includes response.body, "Already done"
    assert_not_includes response.body, "confidential"
  end

  test "falls back to the exact title when attendee names are unavailable" do
    post api_v1_meeting_brief_path, params: { title: " weekly STANDUP " }, headers: api_headers, as: :json

    assert_response :success
    assert_equal [ recordings(:standup).id ], response.parsed_body.fetch("meetings").pluck("id")
  end

  test "bounds the inputs" do
    post api_v1_meeting_brief_path, params: { title: "A", attendee_names: Array.new(101, "Priya") },
      headers: api_headers, as: :json

    assert_response :unprocessable_content
  end

  test "rejects titles that cannot be used for matching" do
    [ 42, "Review\0sync", "  " ].each do |title|
      post api_v1_meeting_brief_path, params: { title: }, headers: api_headers, as: :json
      assert_response :unprocessable_content
    end
  end
end
