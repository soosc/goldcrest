require "test_helper"

class Recordings::RewritesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { sign_in_as users(:one) }

  test "writes a ready meeting's notes again" do
    assert_enqueued_with(job: ProcessRecordingJob) do
      post recording_rewrite_path(recordings(:standup))
    end

    assert_redirected_to recording_path(recordings(:standup))
    assert_equal "summarizing", recordings(:standup).reload.status
  end

  test "leaves a meeting that isn't ready alone" do
    assert_no_enqueued_jobs do
      post recording_rewrite_path(recordings(:pending))
    end

    assert_redirected_to recording_path(recordings(:pending))
    assert_equal "transcribing", recordings(:pending).reload.status
  end

  test "can't touch another user's meeting" do
    post recording_rewrite_path(recordings(:other_users))

    assert_response :not_found
    assert_equal "ready", recordings(:other_users).reload.status
  end

  test "writes the notes again with another template, or none" do
    post recording_rewrite_path(recordings(:standup)), params: { template: note_templates(:sales).key }
    assert_equal "Sales call", recordings(:standup).reload.template_name

    recordings(:standup).update!(status: "ready")
    post recording_rewrite_path(recordings(:standup)), params: { template: "" }
    assert_nil recordings(:standup).reload.template_name
  end

  test "won't use someone else's template" do
    assert_no_enqueued_jobs do
      post recording_rewrite_path(recordings(:standup)), params: { template: note_templates(:two_private).key }
    end

    assert_equal "Choose a template you can use, or none.", flash[:alert]
    assert_equal [ "ready", nil ], [ recordings(:standup).reload.status, recordings(:standup).template_name ]
  end
end
