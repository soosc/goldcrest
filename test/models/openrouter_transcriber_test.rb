require "test_helper"

class OpenrouterTranscriberTest < ActiveSupport::TestCase
  test "sends the audio as base64 WAV and returns the text" do
    requests = []
    audio = wav([ 1, 1000 ])
    transcriber = answering(transcriber(), openrouter_response(200, { text: " Hello there. " }.to_json), requests:)

    assert_equal "Hello there.", transcriber.transcribe(audio)
    request = requests.sole
    body = JSON.parse(request.body)
    assert_equal "Bearer test-key", request["Authorization"]
    assert_equal "openai/gpt-transcribe", body["model"]
    assert_equal({ "data" => Base64.strict_encode64(audio), "format" => "wav" }, body["input_audio"])
  end

  test "retries later when OpenRouter or its provider is busy or down" do
    [ 408, 429, 502, 503 ].each do |code|
      assert_raises(Recording::TransientError) { answering(transcriber(), openrouter_response(code, "{}")).transcribe(wav([ 1, 1000 ])) }
    end
  end

  test "retries later when the provider fails after OpenRouter has answered" do
    answer = openrouter_response(200, { error: { code: 502, message: "Provider returned error" } }.to_json)

    error = assert_raises(Recording::TransientError) { answering(transcriber(), answer).transcribe(wav([ 1, 1000 ])) }
    assert_includes error.message, "Provider returned error"
  end

  test "retries later when OpenRouter can't be reached or its answer isn't JSON" do
    assert_raises(Recording::TransientError) { failing(transcriber(), Net::ReadTimeout).transcribe(wav([ 1, 1000 ])) }
    assert_raises(Recording::TransientError) { answering(transcriber(), openrouter_response(200, "<html>")).transcribe(wav([ 1, 1000 ])) }
  end

  test "fails for good on a bad key, with OpenRouter's reason" do
    answer = openrouter_response(401, { error: { code: 401, message: "No auth credentials found" } }.to_json)

    error = assert_raises(Recording::ProcessingError) { answering(transcriber(), answer).transcribe(wav([ 1, 1000 ])) }
    assert_includes error.message, "No auth credentials found"
    assert_includes error.message, "OPENROUTER_TRANSCRIPTION_MODEL"
  end

  test "fails until someone adds credits" do
    answer = openrouter_response(402, { error: { code: 402, message: "Insufficient credits" } }.to_json)

    error = assert_raises(Recording::ProcessingError) { answering(transcriber(), answer).transcribe(wav([ 1, 1000 ])) }
    assert_includes error.message, "out of credits"
  end

  test "asks for a key before calling OpenRouter" do
    error = assert_raises(Recording::ProcessingError) { OpenrouterTranscriber.new(api_key: "", model: "openai/gpt-transcribe").transcribe(wav([ 1, 1000 ])) }

    assert_includes error.message, "OPENROUTER_API_KEY"
  end

  private
    def transcriber
      OpenrouterTranscriber.new(api_key: "test-key", model: "openai/gpt-transcribe")
    end
end
