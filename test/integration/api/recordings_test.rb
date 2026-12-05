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

  test "calendar metadata adds labels while preserving track identifiers" do
    ServerSetting.current.update!(transcription_location: "desktop", desktop_uploads_audio: false)
    attendees = [ { name: "Priya", current_user: true }, { name: "Alex", current_user: false } ]
    segments = %w[ You Others ].map { |speaker| { speaker:, starts_at_ms: 0, ends_at_ms: 200, text: "Hello" } }

    post api_v1_recordings_path, params: {
      title: "Weekly check-in", calendar_attendees: attendees.to_json, transcript_segments: segments.to_json
    }, headers: api_headers

    assert_response :created
    recording = response.parsed_body.fetch("recording")
    assert_equal "Weekly check-in", recording["title"]
    assert_equal %w[ Priya Alex ], recording["calendar_attendees"]
    assert_equal [ [ "You", "Priya (you)" ], [ "Others", "Alex (invited)" ] ], recording["transcript"].pluck("speaker", "speaker_label")
    assert_includes users(:one).recordings.find(recording["id"]).transcript_text, "Priya (you): Hello"
    assert_includes users(:one).recordings.find(recording["id"]).transcript_text, "Alex (invited): Hello"
  end

  test "rejects malformed calendar metadata and enforces attendee limits" do
    post api_v1_recordings_path, params: { calendar_attendees: "{" }, headers: api_headers
    assert_response :bad_request

    [ { name: "Not an array" }, [ { name: "A" * 201, current_user: false } ],
      [ { name: "Alex", current_user: "false" } ], Array.new(101, { name: nil, current_user: false }) ].each do |attendees|
      post api_v1_recordings_path, params: { calendar_attendees: attendees.to_json }, headers: api_headers
      assert_response :unprocessable_content
      assert_includes response.parsed_body.fetch("details").join, "Calendar attendees"
    end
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

  test "settings tell the desktop app where to transcribe and whether to send audio" do
    get api_v1_settings_path, headers: api_headers
    assert_equal({ "transcription_location" => "server", "desktop_uploads_audio" => true }, response.parsed_body)

    with_transcription("desktop", desktop_uploads_audio: false) do
      get api_v1_settings_path, headers: api_headers
      assert_equal({ "transcription_location" => "desktop", "desktop_uploads_audio" => false }, response.parsed_body)
    end
  end

  test "settings need a token" do
    get api_v1_settings_path, headers: { "Accept" => "application/json" }

    assert_response :unauthorized
  end

  test "uploads the Mac's transcript without audio when Macs transcribe" do
    segments = [ { speaker: "You", starts_at_ms: 0, ends_at_ms: 900, text: "Hello." } ]

    with_transcription("desktop", desktop_uploads_audio: false) do
      post api_v1_recordings_path, params: { title: "Desk check", transcript_segments: segments.to_json }, headers: api_headers
    end

    assert_response :created
    assert_equal "desktop", response.parsed_body.dig("recording", "transcribed_on")
    recording = users(:one).recordings.find(response.parsed_body.dig("recording", "id"))
    assert_equal [ "Hello." ], recording.transcript_segments.map(&:text)
    assert_empty recording.audio_tracks
  end

  test "turns away audio and missing transcripts when Macs transcribe and keep the audio" do
    with_transcription("desktop", desktop_uploads_audio: false) do
      post api_v1_recordings_path, params: { transcript_segments: "[]", microphone_audio: wav_upload([ 2, 1000 ]) }, headers: api_headers
      assert_response :unprocessable_content
      assert_includes response.parsed_body["details"].join, "doesn't accept meeting audio"

      post api_v1_recordings_path, params: { microphone_audio: wav_upload([ 2, 1000 ]) }, headers: api_headers
      assert_response :unprocessable_content
      assert_includes response.parsed_body["details"].join, "desktop app"
    end
  end

  test "transcript segments must be a JSON array" do
    with_transcription("desktop") do
      post api_v1_recordings_path, params: { transcript_segments: "not json" }, headers: api_headers
      assert_response :bad_request

      post api_v1_recordings_path, params: { transcript_segments: { speaker: "You" } }, headers: api_headers
      assert_response :bad_request
    end
  end
end
