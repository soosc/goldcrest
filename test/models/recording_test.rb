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

  test "on a desktop-transcribing server, takes the Mac's transcript instead of audio" do
    with_transcription("desktop", desktop_uploads_audio: false) do
      recording = @user.recordings.create!(desktop_transcript: DESKTOP_TRANSCRIPT)

      assert_equal "desktop", recording.transcribed_on
      assert_equal [ [ "You", 0, 1500, "Hello there." ], [ "Others", 2000, 2000, "Hi." ] ],
        recording.transcript_segments.map { |segment| [ segment.speaker, segment.starts_at_ms, segment.ends_at_ms, segment.text ] }
    end
  end

  test "on a desktop-transcribing server, needs the transcript, and turns away audio unless the admin allows it" do
    with_transcription("desktop", desktop_uploads_audio: false) do
      assert_match "desktop app", errors_for(microphone_audio: wav_blob([ 1, 1000 ]))
      assert_match "doesn't accept meeting audio", errors_for(desktop_transcript: DESKTOP_TRANSCRIPT, microphone_audio: wav_blob([ 1, 1000 ]))
    end

    with_transcription("desktop", desktop_uploads_audio: true) do
      assert @user.recordings.create(desktop_transcript: DESKTOP_TRANSCRIPT, microphone_audio: wav_blob([ 1, 1000 ])).persisted?
    end
  end

  test "turns away a desktop transcript that isn't a list of segments, or is too long" do
    with_transcription("desktop") do
      [ "words", [ "words" ], [ { "speaker" => "Narrator", "starts_at_ms" => 0, "ends_at_ms" => 1, "text" => "Hi" } ] ].each do |transcript|
        assert_not @user.recordings.create(desktop_transcript: transcript).persisted?, transcript.inspect
      end

      stub_const(Recording, :MAX_DESKTOP_SEGMENTS, 1) do
        assert_not @user.recordings.create(desktop_transcript: DESKTOP_TRANSCRIPT).persisted?
      end
    end
  end

  test "a server-transcribing server ignores a desktop transcript and transcribes the audio itself" do
    recording = @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]), desktop_transcript: DESKTOP_TRANSCRIPT)

    assert_equal "server", recording.transcribed_on
    assert_empty recording.transcript_segments
  end

  test "process! writes notes from the Mac's transcript without sending anything to be transcribed" do
    transcriber = FakeTranscriber.new
    recording = with_transcription("desktop") { @user.recordings.create!(desktop_transcript: DESKTOP_TRANSCRIPT) }

    with_providers(transcriber:) { recording.process! }

    assert_empty transcriber.calls
    assert_equal "ready", recording.reload.status
    assert_equal [ "Hello there.", "Hi." ], recording.transcript_segments.map(&:text)
  end

  test "process! won't send a server recording's audio out once Macs transcribe" do
    transcriber = FakeTranscriber.new
    recording = @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))

    with_transcription("desktop") do
      error = with_providers(transcriber:) { assert_raises(Recording::ProcessingError) { recording.process! } }
      assert_match "won't send this recording's audio out", error.message

      with_providers(transcriber:) { recordings(:standup).process! }
      assert_equal "ready", recordings(:standup).reload.status
    end

    assert_empty transcriber.calls
  end

  ENHANCED = [
    { "style" => "heading", "depth" => 0, "text" => "Pricing", "from_your_notes" => true, "transcript_at_seconds" => [] },
    { "style" => "point", "depth" => 1, "text" => "Too high for SMB", "from_your_notes" => false, "transcript_at_seconds" => [ 61 ] },
    "junk"
  ].freeze

  test "process! writes up the typed notes, telling the model when each line was typed" do
    recording = @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]), notes: "pricing\n\nq3??", notes_typed_at_ms: [ 75_000, nil, "x" ])
    summarizer = FakeSummarizer.new(FakeSummarizer.new.summarize.merge("enhanced_notes" => ENHANCED))

    with_providers(summarizer:) { recording.process! }
    recording.reload

    assert_equal "[01:15] pricing\n\nq3??", summarizer.calls.last[:notes]
    assert_equal [ [ "heading", "Pricing", true, [] ], [ "point", "Too high for SMB", false, [ 61_000 ] ] ],
      recording.note_blocks.map { |block| [ block.style, block.text, block.from_notes, block.transcript_at_ms ] }
  end

  test "process! writes no enhanced notes when nothing was typed, whatever the model sends" do
    recording = @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]))
    summarizer = FakeSummarizer.new(FakeSummarizer.new.summarize.merge("enhanced_notes" => ENHANCED))

    with_providers(summarizer:) { recording.process! }

    assert_empty recording.reload.note_blocks
    assert_nil summarizer.calls.last[:notes]
  end

  test "keeps the times notes were typed as whole milliseconds, within a day, and caps how many" do
    recording = @user.recordings.new(notes_typed_at_ms: [ "12", -5, 1.5, nil, 10.days.in_milliseconds ])
    assert_equal [ 12, 0, 1, nil, 1.day.in_milliseconds ], recording.notes_typed_at_ms

    recording.notes_typed_at_ms = Array.new(Recording::MAX_NOTE_LINES + 1, 0)
    assert_not recording.valid?
    assert_predicate recording.errors[:notes_typed_at_ms], :any?
  end

  test "edits the enhanced notes, keeping what the owner left alone" do
    recording = recordings(:standup)

    assert recording.edit_enhanced_notes("# Upload endpoint\n  - Ships this week; Priya writes the desktop client by Friday\n- Check the docs")

    blocks = recording.reload.note_blocks
    assert_equal [ true, false, true ], blocks.map(&:from_notes)
    assert_equal [ 0, 13_000 ], blocks.second.transcript_at_ms
    assert_not_nil recording.enhanced_notes_edited_at
  end

  test "turns away edited notes that are too long" do
    recording = recordings(:standup)

    assert_not recording.edit_enhanced_notes("x" * (Recording::ENHANCED_NOTES_TEXT_LENGTH + 1))
    assert_predicate recording.errors[:enhanced_notes], :any?
    assert_equal 2, recording.reload.note_blocks.size
  end

  test "rewrite_notes queues a ready recording to be summarized again, without transcribing" do
    recording = recordings(:standup)

    assert_enqueued_with(job: ProcessRecordingJob, args: [ recording, { transcribe: false } ]) do
      assert recording.rewrite_notes
    end
    assert_equal "summarizing", recording.reload.status

    assert_no_enqueued_jobs { assert_not recording.rewrite_notes }
  end

  test "process! without transcribing writes the notes again from the transcript it has, replacing edits" do
    recording = recordings(:standup)
    recording.microphone_audio.attach(wav_blob([ 2, 1000 ]))
    recording.update!(enhanced_notes_edited_at: Time.current)
    transcriber = FakeTranscriber.new

    with_providers(transcriber:) { recording.process!(transcribe: false) }

    assert_empty transcriber.calls
    assert_equal 2, recording.transcript_segments.count
    assert_equal [ "ready", nil ], [ recording.reload.status, recording.enhanced_notes_edited_at ]
  end

  test "writes the notes with the template asked for, the owner's default, or none" do
    @user.update!(default_template_key: "standup")

    assert_equal "Standup", @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ])).template_name
    assert_equal "Retro", @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]), template_key: note_templates(:retro).key).template_name
    assert_nil @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]), template_key: "").template_name
  end

  test "turns away a template the owner can't use, but lets a vanished default go" do
    recording = Recording.new(user: @user, microphone_audio: wav_blob([ 2, 1000 ]), template_key: note_templates(:two_private).key)
    assert_not recording.valid?
    assert_includes recording.errors[:base], "Choose a template you can use, or none."

    @user.update!(default_template_key: note_templates(:retro).key)
    note_templates(:retro).destroy!
    assert_nil @user.reload.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ])).template_name
  end

  test "process! hands the template to the notes model and keeps its notes even when nothing was typed" do
    recording = @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]), template_key: "standup")
    summarizer = FakeSummarizer.new(FakeSummarizer.new.summarize.merge("enhanced_notes" => ENHANCED))

    with_providers(summarizer:) { recording.process! }

    assert_equal({ name: "Standup", sections: NoteTemplate::BUILT_IN.fetch("standup").sections }, summarizer.calls.last[:template])
    assert_equal 2, recording.reload.note_blocks.size
  end

  test "rewrite_notes can switch to another template or none" do
    recording = recordings(:standup)

    recording.rewrite_notes(template: note_templates(:retro))
    assert_equal [ "Retro", note_templates(:retro).sections ], [ recording.reload.template_name, recording.template_sections ]

    recording.update!(status: "ready")
    recording.rewrite_notes(template: nil)
    assert_nil recording.reload.template_name

    recording.update!(status: "ready", template: NoteTemplate::BUILT_IN.fetch("standup"))
    recording.rewrite_notes
    assert_equal "Standup", recording.reload.template_name
  end

  DESKTOP_TRANSCRIPT = [
    { "speaker" => "You", "starts_at_ms" => 0, "ends_at_ms" => 1500, "text" => " Hello  there. " },
    { "speaker" => "Others", "starts_at_ms" => "2000", "ends_at_ms" => 2000, "text" => "Hi." }
  ].freeze

  private
    def errors_for(attributes)
      @user.recordings.new(attributes).tap(&:valid?).errors.full_messages.to_sentence
    end
end
