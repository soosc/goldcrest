require "test_helper"

class RecordingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { @user = users(:one) }

  test "needs at least one audio track" do
    recording = @user.recordings.new

    assert_not recording.valid?
    assert_predicate recording.errors[:base], :any?
  end

  test "only takes WAV audio" do
    recording = @user.recordings.new(meeting_audio: { io: StringIO.new("not audio"), filename: "notes.txt", content_type: "text/plain" })

    assert_not recording.valid?
    assert_includes recording.errors[:meeting_audio], "must be a WAV file"
  end

  test "is processed after it's uploaded" do
    assert_enqueued_with(job: ProcessRecordingJob) do
      @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))
    end
  end

  test "caps how many recordings a user can have" do
    stub_const(Recording, :MAX_PER_USER, @user.recordings.count) do
      recording = @user.recordings.create(microphone_audio: wav_blob([ 1, 1000 ]))

      assert_not recording.persisted?
      assert_predicate recording.errors[:base], :any?
    end
  end

  test "process! transcribes both tracks in time order and writes the notes" do
    recording = @user.recordings.create!(microphone_audio: wav_blob([ 2, 0 ], [ 3, 1000 ]), meeting_audio: wav_blob([ 4, 1000 ]))
    transcriber = FakeTranscriber.new("Hello from my mic", "Hello from the call")
    summarizer = FakeSummarizer.new

    with_providers(transcriber:, summarizer:) { recording.process! }
    recording.reload

    assert_equal "ready", recording.status
    assert_equal [ [ "You", "Hello from my mic" ], [ "Others", "Hello from the call" ] ],
      recording.transcript_segments.map { |segment| [ segment.speaker, segment.text ] }.sort_by(&:first).reverse
    assert_equal "Roadmap review", recording.title
    assert_equal [ "Ship v0" ], recording.decisions
    assert_equal [ "Pick a launch date" ], recording.follow_ups

    item = recording.action_items.sole
    assert_equal [ "Write the client", "Sam", Date.new(2026, 12, 4), 3_000 ], [ item.description, item.owner, item.due_on, item.transcript_at_ms ]
    assert_includes summarizer.calls.sole[:transcript], "] You: Hello from my mic"
  end

  test "process! keeps a title the owner gave" do
    recording = @user.recordings.create!(title: "Board meeting", microphone_audio: wav_blob([ 2, 1000 ]))

    with_providers { recording.process! }

    assert_equal "Board meeting", recording.reload.title
  end

  test "process! tidies notes that don't fit" do
    recording = @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))
    notes = {
      "title" => "x" * 500, "summary" => "Fine.", "decisions" => [ "", nil, "Real decision" ] + Array.new(60, "More"),
      "action_items" => [ { "description" => "Do it", "owner" => nil, "due_on" => "next friday", "transcript_at_seconds" => -5 }, "junk", { "description" => "" } ],
      "follow_ups" => nil
    }

    with_providers(summarizer: FakeSummarizer.new(notes)) { recording.process! }
    recording.reload

    assert_equal Recording::TITLE_LENGTH, recording.title.length
    assert_equal "Real decision", recording.decisions.first
    assert_equal Recording::Processable::MAX_LIST_ITEMS, recording.decisions.size
    assert_equal [], recording.follow_ups
    item = recording.action_items.sole
    assert_nil item.due_on
    assert_equal 0, item.transcript_at_ms
  end

  test "process! fails when there's no speech" do
    recording = @user.recordings.create!(microphone_audio: wav_blob([ 5, 0 ]))

    with_providers do
      assert_raises(Recording::ProcessingError) { recording.process! }
    end
  end

  test "process! replaces an earlier transcript" do
    recording = recordings(:standup)
    recording.microphone_audio.attach(wav_blob([ 2, 1000 ]))

    with_providers(transcriber: FakeTranscriber.new("Fresh words")) { recording.process! }

    assert_equal [ "Fresh words" ], recording.transcript_segments.reload.map(&:text)
  end

  test "transcript_text labels each line with its time and speaker" do
    assert_equal "[00:00] You: Let's ship the upload endpoint this week.\n[00:12] Others: Agreed, I'll write the desktop client by Friday.",
      recordings(:standup).transcript_text
  end

  private
    def stub_const(klass, name, value)
      original = klass.send(:remove_const, name)
      klass.const_set(name, value)
      yield
    ensure
      klass.send(:remove_const, name)
      klass.const_set(name, original)
    end
end
