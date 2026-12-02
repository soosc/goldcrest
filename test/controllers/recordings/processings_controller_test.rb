require "test_helper"

class Recordings::ProcessingsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { sign_in_as users(:one) }

  test "tries a failed recording again" do
    assert_enqueued_with(job: ProcessRecordingJob) do
      post recording_processing_path(recordings(:broken))
    end

    assert_redirected_to recording_path(recordings(:broken))
    assert_equal [ "uploaded", nil ], [ recordings(:broken).reload.status, recordings(:broken).failure_message ]
  end

  test "leaves a recording that didn't fail alone" do
    assert_no_enqueued_jobs do
      post recording_processing_path(recordings(:standup))
    end

    assert_equal "ready", recordings(:standup).reload.status
  end

  test "can't touch another user's recording" do
    post recording_processing_path(recordings(:other_users))

    assert_response :not_found
  end
end
