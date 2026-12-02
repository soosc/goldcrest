require "test_helper"

class MeetingSummarizerTest < ActiveSupport::TestCase
  Block = Struct.new(:type, :text, keyword_init: true)
  Message = Struct.new(:stop_reason, :content, keyword_init: true)

  NOTES = { "title" => "Standup", "summary" => "Short.", "decisions" => [], "action_items" => [], "follow_ups" => [] }.freeze

  test "returns the notes Claude writes" do
    summarizer = summarizer_answering(Message.new(stop_reason: :end_turn, content: [ Block.new(type: :text, text: NOTES.to_json) ]))

    assert_equal NOTES, summarize(summarizer)
  end

  test "sends the transcript and notes as data, with the meeting's date" do
    prompts = []
    summarizer = summarizer_answering(Message.new(stop_reason: :end_turn, content: [ Block.new(type: :text, text: NOTES.to_json) ]), prompts:)

    summarize(summarizer)

    assert_includes prompts.sole, "Date: 2026-11-30"
    assert_includes prompts.sole, "<transcript>\n[00:00] You: Hello\n</transcript>"
    assert_includes prompts.sole, "<notes>\n(none)\n</notes>"
  end

  test "fails for good when Claude refuses or runs out of room" do
    [ :refusal, :max_tokens ].each do |stop_reason|
      summarizer = summarizer_answering(Message.new(stop_reason:, content: []))

      assert_raises(Recording::ProcessingError) { summarize(summarizer) }
    end
  end

  test "retries later when Claude is busy" do
    error = Anthropic::Errors::RateLimitError.new(url: URI("https://api.anthropic.com"), status: 429, headers: {}, body: nil, request: nil, response: nil)

    assert_raises(Recording::TransientError) { summarize(summarizer_raising(error)) }
  end

  test "fails for good on a bad key" do
    error = Anthropic::Errors::AuthenticationError.new(url: URI("https://api.anthropic.com"), status: 401, headers: {}, body: nil, request: nil, response: nil)

    assert_raises(Recording::ProcessingError) { summarize(summarizer_raising(error)) }
  end

  test "asks for a key before calling Claude" do
    error = assert_raises(Recording::ProcessingError) { summarize(MeetingSummarizer.new(api_key: nil, model: "claude-opus-5-5")) }

    assert_includes error.message, "ANTHROPIC_API_KEY"
  end

  private
    def summarize(summarizer)
      summarizer.summarize(title: "Standup", held_at: Time.zone.parse("2026-11-30 09:00"), notes: nil, transcript: "[00:00] You: Hello")
    end

    def summarizer_answering(message, prompts: [])
      MeetingSummarizer.new(api_key: "test-key", model: "claude-opus-5-5").tap do |summarizer|
        summarizer.define_singleton_method(:request) { |prompt| prompts.push(prompt).then { message } }
      end
    end

    def summarizer_raising(error)
      MeetingSummarizer.new(api_key: "test-key", model: "claude-opus-5-5").tap do |summarizer|
        summarizer.define_singleton_method(:request) { |_prompt| raise error }
      end
    end
end
