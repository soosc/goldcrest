require "test_helper"

class Recording::SearchTest < ActiveSupport::TestCase
  setup { @user = users(:one) }

  test "finds words in any order and form, across the notes and the transcript" do
    result = search("endpoints shipping").sole

    assert_equal recordings(:standup), result.recording
    assert_equal [ "summary", "decisions and follow-ups", "transcript" ], result.matches.pluck(:field)
    assert_includes result.matches.find { it[:field] == "summary" }[:text], "**ship**"
  end

  test "returns the written-up note lines that match, with the moments they cite" do
    notes = search("Priya writes").sole.matches.select { it[:field] == "notes" }

    assert_equal [ { field: "notes", text: "Ships this week; Priya writes the desktop client by Friday", cites: [ "00:00", "00:13" ] } ], notes
  end

  test "returns transcript passages with the lines around them, labelled by calendar names" do
    recordings(:standup).update!(calendar_attendees: [ { "name" => "Sam", "current_user" => true }, { "name" => "Priya", "current_user" => false } ])

    passage = search("friday").sole.matches.find { it[:field] == "transcript" }

    assert_equal [ "00:12", "Priya (invited)", transcript_segments(:standup_reply) ], passage.values_at(:at, :speaker, :segment)
    assert_equal [ "[00:00] Sam (you): Let's ship the upload endpoint this week.", "[00:12] Priya (invited): Agreed, I'll write the desktop client by Friday." ],
      passage[:context]
  end

  test "understands phrases, OR and leaving words out" do
    assert_equal [ recordings(:standup) ], search('"desktop client"').map(&:recording)
    assert_empty search('"client desktop"')
    assert_equal [ recordings(:standup) ], search("zebra OR friday").map(&:recording)
    assert_empty search("friday -desktop")
  end

  test "ranks a meeting about the words above one that only mentions them" do
    mention = @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]), title: "Hiring sync", status: "ready", summary: "We touched on pricing once.")
    focus = @user.recordings.create!(microphone_audio: wav_blob([ 2, 1000 ]), title: "Pricing review", status: "ready",
      summary: "Pricing tiers, pricing pages and pricing experiments.", decisions: [ "Test a new pricing tier" ])

    assert_equal [ focus, mention ], search("pricing").map(&:recording)
  end

  test "matches text with no searchable words as typed" do
    recordings(:standup).update!(notes: "Coverage must stay at 100%!")

    result = search("%!").sole
    assert_equal [ "typed notes" ], result.matches.pluck(:field)
    assert_empty search("?!")
  end

  test "only searches the recordings it's given" do
    assert_empty search("confidential")
    assert_empty Recording::Search.new(@user.recordings.where(started_at: ...Date.new(2026, 11, 1)), "friday").results(limit: 10)
    assert_empty search("   ")
  end

  private
    def search(query)
      Recording::Search.new(@user.recordings, query).results(limit: 10)
    end
end
