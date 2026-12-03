# Stands in for OpenRouter's side of the conversation, so the OpenRouter clients' tests never reach the network.
module OpenrouterTestHelper
  # Makes client answer every request with answer, and keeps the requests it sent in requests.
  def answering(client, answer, requests: [])
    client.tap { |it| it.define_singleton_method(:deliver) { |request| requests.push(request).then { answer } } }
  end

  def failing(client, error)
    client.tap { |it| it.define_singleton_method(:deliver) { |_request| raise error } }
  end

  def openrouter_response(code, body)
    Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new("1.1", code.to_s, "").tap do |answer|
      answer.instance_variable_set(:@body, body)
      answer.instance_variable_set(:@read, true)
    end
  end
end

ActiveSupport.on_load(:active_support_test_case) { include OpenrouterTestHelper }
