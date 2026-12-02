require "test_helper"

class Api::RecordingsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "needs a valid token" do
    get api_v1_account_path, headers: { "Accept" => "application/json" }
    assert_response :unauthorized

    get api_v1_account_path, headers: { "Authorization" => "Bearer goldcrest_wrong", "Accept" => "application/json" }
    assert_response :unauthorized
    assert_equal "Send a valid API token as a Bearer token.", response.parsed_body["error"]
  end

  test "a browser session isn't enough" do
    sign_in_as users(:one)

    get api_v1_recordings_path, headers: { "Accept" => "application/json" }

    assert_response :unauthorized
  end

  test "account says whose token it is" do
    get api_v1_account_path, headers: api_headers

    assert_response :success
    assert_equal "one@example.com", response.parsed_body["email_address"]
    assert_equal "Work laptop", response.parsed_body.dig("api_token", "name")
  end

  test "lists only the token owner's recordings, newest first" do
    get api_v1_recordings_path(limit: 2), headers: api_headers

    assert_response :success
    ids = response.parsed_body["recordings"].pluck("id")
    assert_equal 2, ids.size
    assert_not_includes ids, recordings(:other_users).id
  end

  test "shows a recording's notes and transcript" do
    get api_v1_recording_path(recordings(:standup)), headers: api_headers

    body = response.parsed_body["recording"]
    assert_equal "ready", body["status"]
    assert_equal [ "Ship the upload endpoint this week" ], body["decisions"]
    assert_equal "Priya", body["action_items"].sole["owner"]
    assert_equal 2, body["transcript"].size
  end

  test "another user's recording is not found" do
    get api_v1_recording_path(recordings(:other_users)), headers: api_headers

    assert_response :not_found
    assert_not_includes response.body, "confidential"
  end

  test "uploads a recording" do
    params = {
      title: "Design review", started_at: "2026-12-01T15:00:00Z", notes: "Bring the mockups.", draft_transcript: "hello",
      microphone_audio: wav_upload([ 2, 1000 ], filename: "microphone.wav"), meeting_audio: wav_upload([ 2, 1000 ], filename: "meeting.wav")
    }

    assert_enqueued_with(job: ProcessRecordingJob) do
      post api_v1_recordings_path, params:, headers: api_headers
    end

    assert_response :created
    recording = users(:one).recordings.find(response.parsed_body.dig("recording", "id"))
    assert_equal [ "Design review", "uploaded", "Bring the mockups." ], [ recording.title, recording.status, recording.notes ]
    assert_equal Time.utc(2026, 12, 1, 15), recording.started_at
    assert recording.meeting_audio.attached?
    assert_equal api_v1_recording_url(recording), response.location
  end

  test "an upload without audio says what's wrong" do
    post api_v1_recordings_path, params: { title: "Nothing" }, headers: api_headers

    assert_response :unprocessable_content
    assert_includes response.parsed_body["details"].join, "audio track"
  end

  test "an upload can't pick its owner or status" do
    post api_v1_recordings_path, params: { user_id: users(:two).id, status: "ready", microphone_audio: wav_upload([ 2, 1000 ]) }, headers: api_headers

    recording = Recording.find(response.parsed_body.dig("recording", "id"))
    assert_equal [ users(:one), "uploaded" ], [ recording.user, recording.status ]
  end

  test "tries a failed recording again" do
    assert_enqueued_with(job: ProcessRecordingJob) do
      post api_v1_recording_processing_path(recordings(:broken)), headers: api_headers
    end

    assert_response :accepted
    assert_equal "uploaded", response.parsed_body.dig("recording", "status")
    assert_nil recordings(:broken).reload.failure_message
  end

  test "won't try a recording again unless it failed" do
    assert_no_enqueued_jobs do
      post api_v1_recording_processing_path(recordings(:standup)), headers: api_headers
    end

    assert_response :conflict
    assert_equal "ready", recordings(:standup).reload.status
  end

  test "can't try another user's recording again" do
    post api_v1_recording_processing_path(recordings(:other_users)), headers: api_headers

    assert_response :not_found
  end
end
