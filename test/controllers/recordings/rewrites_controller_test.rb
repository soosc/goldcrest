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
end
