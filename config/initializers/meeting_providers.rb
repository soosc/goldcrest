# The key and models for OpenAI, which transcribes recordings and writes their notes. Each comes from the app's
# credentials or, failing that, the environment, so a self-hosted server can use either.
Rails.application.configure do
  credentials = Rails.application.credentials

  config.x.openai_api_key = credentials.dig(:openai, :api_key) || ENV["OPENAI_API_KEY"]
  config.x.transcription_model = credentials.dig(:openai, :transcription_model) || ENV.fetch("OPENAI_TRANSCRIPTION_MODEL", "gpt-transcribe")
  config.x.notes_model = credentials.dig(:openai, :notes_model) || ENV.fetch("OPENAI_NOTES_MODEL", "gpt-6.2-sol")
end
