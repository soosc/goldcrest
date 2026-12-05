require "test_helper"

class OpenrouterSummarizerTest < ActiveSupport::TestCase
  NOTES = { "title" => "Standup", "summary" => "Short.", "decisions" => [], "action_items" => [], "follow_ups" => [], "enhanced_notes" => [] }.freeze

  test "returns the notes the model writes" do
    assert_equal NOTES, summarize(answering(summarizer, answer_with(NOTES.to_json)))
  end

  test "asks for strict JSON notes from providers that honor it, and sends the transcript and notes as data" do
    requests = []

    summarize(answering(summarizer, answer_with(NOTES.to_json), requests:))

    request = requests.sole
    body = JSON.parse(request.body)
    prompt = body["messages"].find { |message| message["role"] == "user" }["content"]
    assert_equal "Bearer test-key", request["Authorization"]
    assert_equal "openai/gpt-6.2-sol", body["model"]
    assert_equal({ "require_parameters" => true }, body["provider"])
    assert_equal({ "name" => "meeting_notes", "strict" => true }, body.dig("response_format", "json_schema").except("schema"))
    assert_includes prompt, "Date: 2026-11-30"
    assert_includes prompt, "<transcript>\n[00:00] You: Hello\n</transcript>"
    assert_includes prompt, "<notes>\n(none)\n</notes>"
    assert_not_includes prompt, "<template"
    assert_includes body.dig("response_format", "json_schema", "schema", "required"), "enhanced_notes"
  end

  test "sends the template when there is one" do
    requests = []

    answering(summarizer, answer_with(NOTES.to_json), requests:)
      .summarize(title: "Standup", held_at: Time.zone.parse("2026-11-30 09:00"), notes: nil, transcript: "[00:00] You: Hello",
        template: { name: "Say \"hi\"", sections: "Done\nNext" })

    prompt = JSON.parse(requests.sole.body)["messages"].find { |message| message["role"] == "user" }["content"]
    assert_includes prompt, "<template name=\"Say hi\">\nDone\nNext\n</template>"
  end

  test "every object in the schema is strict, as structured outputs need" do
    objects = [ OpenrouterSummarizer::SCHEMA, OpenrouterSummarizer::SCHEMA.dig(:properties, :action_items, :items),
      OpenrouterSummarizer::SCHEMA.dig(:properties, :enhanced_notes, :items) ]

    objects.each do |object|
      assert_equal false, object[:additionalProperties]
      assert_equal object[:properties].keys.map(&:to_s).sort, object[:required].sort
    end
  end

  test "fails for good when the model refuses or runs out of room" do
    {
      choice(content: nil, refusal: "I can't help with that.") => "declined",
      choice(content: nil, finish_reason: "content_filter") => "declined",
      choice(content: "{\"title\":", finish_reason: "length") => "length limit"
    }.each do |answer, message|
      error = assert_raises(Recording::ProcessingError) { summarize(answering(summarizer, ok(answer))) }
      assert_includes error.message, message
    end
  end

  test "retries later when the model fails partway, sends no choices, or sends notes that aren't JSON" do
    [ ok(choice(content: "", finish_reason: "error")), ok(choices: []), answer_with("not json") ].each do |answer|
      assert_raises(Recording::TransientError) { summarize(answering(summarizer, answer)) }
    end
  end

  test "retries later when OpenRouter is busy or can't be reached" do
    assert_raises(Recording::TransientError) { summarize(answering(summarizer, openrouter_response(429, "{}"))) }
    assert_raises(Recording::TransientError) { summarize(failing(summarizer, Errno::ECONNRESET)) }
  end

  test "fails for good on a bad model, with OpenRouter's reason" do
    answer = openrouter_response(400, { error: { code: 400, message: "openai/gpt-nope is not a valid model ID" } }.to_json)

    error = assert_raises(Recording::ProcessingError) { summarize(answering(summarizer, answer)) }
    assert_includes error.message, "not a valid model ID"
    assert_includes error.message, "OPENROUTER_NOTES_MODEL"
  end

  test "asks for a key before calling OpenRouter" do
    error = assert_raises(Recording::ProcessingError) { summarize(OpenrouterSummarizer.new(api_key: nil, model: "openai/gpt-6.2-sol")) }

    assert_includes error.message, "OPENROUTER_API_KEY"
  end

  private
    def summarizer
      OpenrouterSummarizer.new(api_key: "test-key", model: "openai/gpt-6.2-sol")
    end

    def summarize(summarizer)
      summarizer.summarize(title: "Standup", held_at: Time.zone.parse("2026-11-30 09:00"), notes: nil, transcript: "[00:00] You: Hello")
    end

    def answer_with(content)
      ok(choice(content:))
    end

    # A chat completion with one choice, shaped like OpenRouter's.
    def choice(content:, finish_reason: "stop", refusal: nil)
      { choices: [ { finish_reason:, message: { role: "assistant", content:, refusal: } } ] }
    end

    def ok(body)
      openrouter_response(200, body.to_json)
    end
end
