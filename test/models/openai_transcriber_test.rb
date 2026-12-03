require "test_helper"

class OpenaiTranscriberTest < ActiveSupport::TestCase
  test "sends the audio and returns the text" do
    requests = []
    transcriber = answering(transcriber(), openai_response(Net::HTTPOK, 200, { text: " Hello there. " }.to_json), requests:)

    assert_equal "Hello there.", transcriber.transcribe(wav([ 1, 1000 ]))
    assert_equal "Bearer test-key", requests.sole["Authorization"]
  end

  test "retries later when OpenAI is busy or down" do
    [ openai_response(Net::HTTPTooManyRequests, 429, "{}"), openai_response(Net::HTTPInternalServerError, 500, "oops") ].each do |answer|
      assert_raises(Recording::TransientError) { answering(transcriber(), answer).transcribe(wav([ 1, 1000 ])) }
    end
  end

  test "retries later when OpenAI can't be reached" do
    assert_raises(Recording::TransientError) { failing(transcriber(), Net::ReadTimeout).transcribe(wav([ 1, 1000 ])) }
  end

  test "retries later when OpenAI's answer isn't JSON" do
    answer = openai_response(Net::HTTPOK, 200, "<html>")

    assert_raises(Recording::TransientError) { answering(transcriber(), answer).transcribe(wav([ 1, 1000 ])) }
  end

  test "fails for good on a bad key, with OpenAI's reason" do
    answer = openai_response(Net::HTTPUnauthorized, 401, { error: { message: "Incorrect API key provided" } }.to_json)

    error = assert_raises(Recording::ProcessingError) { answering(transcriber(), answer).transcribe(wav([ 1, 1000 ])) }
    assert_includes error.message, "Incorrect API key provided"
    assert_includes error.message, "OPENAI_TRANSCRIPTION_MODEL"
  end

  test "asks for a key before calling OpenAI" do
    error = assert_raises(Recording::ProcessingError) { OpenaiTranscriber.new(api_key: "", model: "gpt-transcribe").transcribe(wav([ 1, 1000 ])) }

    assert_includes error.message, "OPENAI_API_KEY"
  end

  private
    def transcriber
      OpenaiTranscriber.new(api_key: "test-key", model: "gpt-transcribe")
    end
end
