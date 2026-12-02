# Keys and models for the services that transcribe recordings and write their notes. Each comes from the app's
# credentials or, failing that, the environment, so a self-hosted server can use either.
Rails.application.configure do
  credentials = Rails.application.credentials

  config.x.openai_api_key = credentials.dig(:openai, :api_key) || ENV["OPENAI_API_KEY"]
  config.x.transcription_model = credentials.dig(:openai, :transcription_model) || ENV.fetch("OPENAI_TRANSCRIPTION_MODEL", "gpt-transcribe")
  config.x.anthropic_api_key = credentials.dig(:anthropic, :api_key) || ENV["ANTHROPIC_API_KEY"]
  config.x.summary_model = credentials.dig(:anthropic, :model) || ENV.fetch("ANTHROPIC_MODEL", "claude-opus-5-5")
end
