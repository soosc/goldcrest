require "test_helper"

class OpenaiTranscriberTest < ActiveSupport::TestCase
  test "sends the audio and returns the text" do
    requests = []
    transcriber = transcriber_answering(response(Net::HTTPOK, 200, { text: " Hello there. " }.to_json), requests:)

    assert_equal "Hello there.", transcriber.transcribe(wav([ 1, 1000 ]))
    assert_equal "Bearer test-key", requests.sole["Authorization"]
  end

  test "retries later when OpenAI is busy or down" do
    [ response(Net::HTTPTooManyRequests, 429, "{}"), response(Net::HTTPInternalServerError, 500, "oops") ].each do |answer|
      assert_raises(Recording::TransientError) { transcriber_answering(answer).transcribe(wav([ 1, 1000 ])) }
    end
  end

  test "retries later when OpenAI can't be reached" do
    transcriber = OpenaiTranscriber.new(api_key: "test-key", model: "gpt-transcribe")
    transcriber.define_singleton_method(:deliver) { |_request| raise Net::ReadTimeout }

    assert_raises(Recording::TransientError) { transcriber.transcribe(wav([ 1, 1000 ])) }
  end

  test "fails for good on a bad key, with OpenAI's reason" do
    answer = response(Net::HTTPUnauthorized, 401, { error: { message: "Incorrect API key provided" } }.to_json)

    error = assert_raises(Recording::ProcessingError) { transcriber_answering(answer).transcribe(wav([ 1, 1000 ])) }
    assert_includes error.message, "Incorrect API key provided"
  end

  test "asks for a key before calling OpenAI" do
    error = assert_raises(Recording::ProcessingError) { OpenaiTranscriber.new(api_key: "", model: "gpt-transcribe").transcribe(wav([ 1, 1000 ])) }

    assert_includes error.message, "OPENAI_API_KEY"
  end

  private
    def transcriber_answering(answer, requests: [])
      OpenaiTranscriber.new(api_key: "test-key", model: "gpt-transcribe").tap do |transcriber|
        transcriber.define_singleton_method(:deliver) { |request| requests.push(request).then { answer } }
      end
    end

    def response(klass, code, body)
      klass.new("1.1", code.to_s, "").tap do |answer|
        answer.instance_variable_set(:@body, body)
        answer.instance_variable_set(:@read, true)
      end
    end
end
