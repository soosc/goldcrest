require "test_helper"

class ProcessRecordingJobTest < ActiveJob::TestCase
  test "processes the recording" do
    recording = users(:one).recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))

    with_providers { ProcessRecordingJob.perform_now(recording) }

    assert_equal "ready", recording.reload.status
  end

  test "marks the recording failed when trying again won't help" do
    recording = users(:one).recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))
    transcriber = FakeTranscriber.new(error: Recording::ProcessingError.new("Set OPENROUTER_API_KEY on the server."))

    with_providers(transcriber:) { ProcessRecordingJob.perform_now(recording) }

    assert_equal [ "failed", "Set OPENROUTER_API_KEY on the server." ], [ recording.reload.status, recording.failure_message ]
  end

  test "tries again later when a provider is busy" do
    recording = users(:one).recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))
    transcriber = FakeTranscriber.new(error: Recording::TransientError.new("OpenRouter is busy."))

    assert_enqueued_with(job: ProcessRecordingJob) do
      with_providers(transcriber:) { ProcessRecordingJob.perform_now(recording) }
    end
    assert_equal "transcribing", recording.reload.status
  end

  test "marks the recording failed on an unexpected error, then reports it" do
    recording = users(:one).recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))
    transcriber = FakeTranscriber.new(error: ArgumentError.new("bug"))

    with_providers(transcriber:) do
      assert_raises(ArgumentError) { ProcessRecordingJob.perform_now(recording) }
    end
    assert_equal "failed", recording.reload.status
    assert_includes recording.failure_message, "Try again"
  end

  test "stops quietly when the recording is deleted while it's processed" do
    [ Recording::TransientError.new("busy"), Recording::ProcessingError.new("no"), ArgumentError.new("gone") ].each do |error|
      recording = users(:one).recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))
      transcriber = FakeTranscriber.new
      transcriber.define_singleton_method(:transcribe) do |_wav|
        recording.destroy!
        raise error
      end

      assert_no_enqueued_jobs(only: ProcessRecordingJob) do
        with_providers(transcriber:) { ProcessRecordingJob.perform_now(recording) }
      end
      assert_not Recording.exists?(recording.id), error.class.name
    end
  end

  test "writes the notes again without transcribing" do
    recording = recordings(:standup)
    transcriber = FakeTranscriber.new

    with_providers(transcriber:) { ProcessRecordingJob.perform_now(recording, transcribe: false) }

    assert_empty transcriber.calls
    assert_equal "ready", recording.reload.status
  end
end
