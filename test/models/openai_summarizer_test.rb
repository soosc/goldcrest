require "test_helper"

class OpenaiSummarizerTest < ActiveSupport::TestCase
  NOTES = { "title" => "Standup", "summary" => "Short.", "decisions" => [], "action_items" => [], "follow_ups" => [] }.freeze

  test "returns the notes OpenAI writes" do
    assert_equal NOTES, summarize(answering(summarizer, answer_with(NOTES.to_json)))
  end

  test "asks for strict JSON notes, sends the transcript and notes as data, and doesn't let OpenAI keep them" do
    requests = []

    summarize(answering(summarizer, answer_with(NOTES.to_json), requests:))

    request = requests.sole
    body = JSON.parse(request.body)
    prompt = body["input"].find { |message| message["role"] == "user" }["content"]
    assert_equal "Bearer test-key", request["Authorization"]
    assert_equal "gpt-6.2-sol", body["model"]
    assert_equal false, body["store"]
    assert_equal({ "type" => "json_schema", "name" => "meeting_notes", "strict" => true }, body.dig("text", "format").except("schema"))
    assert_includes prompt, "Date: 2026-11-30"
    assert_includes prompt, "<transcript>\n[00:00] You: Hello\n</transcript>"
    assert_includes prompt, "<notes>\n(none)\n</notes>"
  end

  test "fails for good when OpenAI refuses or runs out of room" do
    refusal = { status: "completed", output: [ { type: "message", content: [ { type: "refusal", refusal: "No." } ] } ] }
    too_long = { status: "incomplete", incomplete_details: { reason: "max_output_tokens" }, output: [] }
    filtered = { status: "incomplete", incomplete_details: { reason: "content_filter" }, output: [] }

    { refusal => "declined", too_long => "length limit", filtered => "content_filter" }.each do |answer, message|
      error = assert_raises(Recording::ProcessingError) { summarize(answering(summarizer, ok(answer))) }
      assert_includes error.message, message
    end
  end

  test "retries later when OpenAI doesn't finish or sends notes that aren't JSON" do
    [ ok(status: "failed", output: []), answer_with("not json") ].each do |answer|
      assert_raises(Recording::TransientError) { summarize(answering(summarizer, answer)) }
    end
  end

  test "retries later when OpenAI is busy or can't be reached" do
    assert_raises(Recording::TransientError) { summarize(answering(summarizer, openai_response(Net::HTTPTooManyRequests, 429, "{}"))) }
    assert_raises(Recording::TransientError) { summarize(failing(summarizer, Errno::ECONNRESET)) }
  end

  test "fails for good on a bad model, with OpenAI's reason" do
    answer = openai_response(Net::HTTPNotFound, 404, { error: { message: "The model does not exist" } }.to_json)

    error = assert_raises(Recording::ProcessingError) { summarize(answering(summarizer, answer)) }
    assert_includes error.message, "The model does not exist"
    assert_includes error.message, "OPENAI_NOTES_MODEL"
  end

  test "asks for a key before calling OpenAI" do
    error = assert_raises(Recording::ProcessingError) { summarize(OpenaiSummarizer.new(api_key: nil, model: "gpt-6.2-sol")) }

    assert_includes error.message, "OPENAI_API_KEY"
  end

  private
    def summarizer
      OpenaiSummarizer.new(api_key: "test-key", model: "gpt-6.2-sol")
    end

    def summarize(summarizer)
      summarizer.summarize(title: "Standup", held_at: Time.zone.parse("2026-11-30 09:00"), notes: nil, transcript: "[00:00] You: Hello")
    end

    # A finished answer, shaped like the Responses API's: a reasoning item, then the message holding the text.
    def answer_with(text)
      ok(status: "completed", output: [
        { type: "reasoning", summary: [] },
        { type: "message", role: "assistant", content: [ { type: "output_text", text:, annotations: [] } ] }
      ])
    end

    def ok(body)
      openai_response(Net::HTTPOK, 200, body.to_json)
    end
end
