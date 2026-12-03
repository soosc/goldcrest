require "test_helper"

class RecordingsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:one) }

  test "requires signing in" do
    sign_out

    get recordings_path

    assert_redirected_to new_session_path
  end

  test "index lists only your meetings" do
    get root_path

    assert_response :success
    assert_select "a", text: recordings(:standup).title
    assert_select "a", text: recordings(:other_users).title, count: 0
  end

  test "show has the notes and transcript" do
    get recording_path(recordings(:standup))

    assert_response :success
    assert_select "h2", text: "Action items"
    assert_select "li", text: /Write the desktop upload client/
    assert_select ".transcript li", count: 2
    assert_select "meta[http-equiv=refresh]", count: 0
  end

  test "show refreshes itself while processing" do
    get recording_path(recordings(:pending))

    assert_select "meta[http-equiv=refresh]"
  end

  test "another user's meeting can't be seen or deleted" do
    get recording_path(recordings(:other_users))
    assert_response :not_found

    assert_no_difference -> { Recording.count } do
      delete recording_path(recordings(:other_users))
    end
    assert_response :not_found
  end

  test "uploads a recording" do
    assert_difference -> { users(:one).recordings.count } do
      post recordings_path, params: { recording: { title: "", microphone_audio: wav_upload([ 2, 1000 ]) } }
    end

    recording = users(:one).recordings.newest_first.first
    assert_redirected_to recording_path(recording)
    assert_equal Recording::DEFAULT_TITLE, recording.title
    assert recording.microphone_audio.attached?
  end

  test "an upload without audio shows the form again" do
    post recordings_path, params: { recording: { title: "Nothing" } }

    assert_response :unprocessable_content
  end

  test "deletes a recording" do
    assert_difference -> { Recording.count }, -1 do
      delete recording_path(recordings(:standup))
    end

    assert_redirected_to recordings_path
    assert_empty TranscriptSegment.where(recording_id: recordings(:standup).id)
  end

  test "the upload page points to the desktop app when Macs transcribe" do
    with_transcription("desktop") do
      get new_recording_path
      assert_select "form input[type=file]", count: 0
      assert_select "p", text: /desktop app/

      assert_no_difference -> { Recording.count } do
        post recordings_path, params: { recording: { microphone_audio: wav_upload([ 2, 1000 ]) } }
      end
      assert_response :unprocessable_content
    end
  end
end
