# The key and models for OpenRouter, which transcribes recordings and writes their notes. Each comes from the app's
# credentials or, failing that, the environment, so a self-hosted server can use either. Model names are OpenRouter's,
# from openrouter.ai/models.
Rails.application.configure do
  credentials = Rails.application.credentials

  config.x.openrouter_api_key = credentials.dig(:openrouter, :api_key) || ENV["OPENROUTER_API_KEY"]
  config.x.transcription_model = credentials.dig(:openrouter, :transcription_model) || ENV.fetch("OPENROUTER_TRANSCRIPTION_MODEL", "openai/gpt-transcribe")
  config.x.notes_model = credentials.dig(:openrouter, :notes_model) || ENV.fetch("OPENROUTER_NOTES_MODEL", "openai/gpt-6.2-sol")
end
