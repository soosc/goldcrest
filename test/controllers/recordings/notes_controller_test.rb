require "test_helper"

class Recordings::NotesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:one) }

  test "edits the notes as plain text" do
    get edit_recording_notes_path(recordings(:standup))

    assert_response :success
    assert_select "textarea", text: /# Upload endpoint\n  - Ships this week/
  end

  test "saves edited notes" do
    patch recording_notes_path(recordings(:standup)), params: { recording: { enhanced_notes_text: "# Upload endpoint\n- Mine now" } }

    assert_redirected_to recording_path(recordings(:standup))
    assert_equal [ "Upload endpoint", "Mine now" ], recordings(:standup).reload.note_blocks.map(&:text)
  end

  test "shows the form again when the notes are too long" do
    stub_const(Recording, :ENHANCED_NOTES_TEXT_LENGTH, 5) do
      patch recording_notes_path(recordings(:standup)), params: { recording: { enhanced_notes_text: "- far too long" } }
    end

    assert_response :unprocessable_content
    assert_select ".errors", text: /too long/
    assert_select "textarea", text: /far too long/
  end

  test "waits until the notes are written" do
    get edit_recording_notes_path(recordings(:pending))

    assert_redirected_to recording_path(recordings(:pending))
  end

  test "can't touch another user's notes" do
    get edit_recording_notes_path(recordings(:other_users))
    assert_response :not_found

    patch recording_notes_path(recordings(:other_users)), params: { recording: { enhanced_notes_text: "- hijacked" } }
    assert_response :not_found
    assert_empty recordings(:other_users).reload.note_blocks
  end
end
