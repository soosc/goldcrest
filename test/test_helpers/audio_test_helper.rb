# Builds WAV audio in memory, so tests don't need recorded files.
module AudioTestHelper
  SAMPLE_RATE = 16_000

  # Each part is [seconds, amplitude]; amplitude 0 is silence and anything else a square wave that loud.
  def wav(*parts, sample_rate: SAMPLE_RATE)
    samples = parts.flat_map do |seconds, amplitude|
      Array.new((seconds * sample_rate).round) { |index| index.even? ? amplitude : -amplitude }
    end
    WavAudio.build(samples.pack("s<*"), sample_rate:)
  end

  def wav_upload(*parts, filename: "audio.wav")
    Rack::Test::UploadedFile.new(StringIO.new(wav(*parts)), "audio/wav", true, original_filename: filename)
  end

  def wav_blob(*parts)
    { io: StringIO.new(wav(*parts)), filename: "audio.wav", content_type: "audio/wav" }
  end

  # Stands in for OpenrouterTranscriber: answers each piece with the next of its replies and remembers what it was sent.
  class FakeTranscriber
    attr_reader :calls

    def initialize(*replies, error: nil)
      @replies = replies
      @error = error
      @calls = []
    end

    def transcribe(wav)
      raise @error if @error

      @calls << wav
      @replies.shift || "words"
    end
  end

  # Stands in for OpenrouterSummarizer.
  class FakeSummarizer
    attr_reader :calls

    def initialize(notes = nil, error: nil)
      @notes = notes
      @error = error
      @calls = []
    end

    def summarize(**arguments)
      raise @error if @error

      @calls << arguments
      @notes || { "title" => "Roadmap review", "summary" => "We reviewed the roadmap.", "decisions" => [ "Ship v0" ],
                  "action_items" => [ { "description" => "Write the client", "owner" => "Sam", "due_on" => "2026-12-04", "transcript_at_seconds" => 3 } ],
                  "follow_ups" => [ "Pick a launch date" ] }
    end
  end

  def with_providers(transcriber: FakeTranscriber.new, summarizer: FakeSummarizer.new)
    Recording.transcriber = transcriber
    Recording.summarizer = summarizer
    yield
  ensure
    Recording.transcriber = nil
    Recording.summarizer = nil
  end
end

ActiveSupport.on_load(:active_support_test_case) { include AudioTestHelper }
ActiveSupport.on_load(:action_dispatch_integration_test) { include AudioTestHelper }
