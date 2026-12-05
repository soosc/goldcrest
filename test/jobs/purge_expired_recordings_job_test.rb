require "test_helper"

class PurgeExpiredRecordingsJobTest < ActiveJob::TestCase
  test "keeps recordings when the policy is disabled" do
    recordings(:standup).update!(created_at: 100.days.ago)

    assert_no_difference "Recording.count" do
      PurgeExpiredRecordingsJob.perform_now
    end
  end

  test "deletes expired server recordings with their notes, transcript and attached audio" do
    ServerSetting.current.update!(retention_days: 30)
    standup = recordings(:standup)
    broken = recordings(:broken)
    recent = recordings(:pending)
    standup.update!(created_at: 31.days.ago)
    broken.update!(created_at: 32.days.ago)
    recent.update!(started_at: 1.year.ago, created_at: 1.day.ago)

    assert_enqueued_with(job: ActiveStorage::PurgeJob, args: [ broken.meeting_audio.blob ]) do
      PurgeExpiredRecordingsJob.perform_now
    end

    assert_not Recording.exists?(id: [ standup.id, broken.id ])
    assert_not ActionItem.exists?(recording_id: standup.id)
    assert_not TranscriptSegment.exists?(recording_id: standup.id)
    assert_empty ActiveStorage::Attachment.where(record_type: "Recording", record_id: broken.id)
    assert Recording.exists?(recent.id)

    assert_no_difference "Recording.count" do
      PurgeExpiredRecordingsJob.perform_now
    end
  end
end
