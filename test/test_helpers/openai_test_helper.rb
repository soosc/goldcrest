# Stands in for OpenAI's side of the conversation, so the OpenAI clients' tests never reach the network.
module OpenaiTestHelper
  # Makes client answer every request with answer, and keeps the requests it sent in requests.
  def answering(client, answer, requests: [])
    client.tap { |it| it.define_singleton_method(:deliver) { |request| requests.push(request).then { answer } } }
  end

  def failing(client, error)
    client.tap { |it| it.define_singleton_method(:deliver) { |_request| raise error } }
  end

  def openai_response(klass, code, body)
    klass.new("1.1", code.to_s, "").tap do |answer|
      answer.instance_variable_set(:@body, body)
      answer.instance_variable_set(:@read, true)
    end
  end
end

ActiveSupport.on_load(:active_support_test_case) { include OpenaiTestHelper }
