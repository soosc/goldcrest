require "test_helper"

class WavAudioTest < ActiveSupport::TestCase
  test "reads the format and length" do
    audio = WavAudio.new(StringIO.new(wav([ 2.5, 1000 ])))

    assert_equal 16_000, audio.sample_rate
    assert_equal 2_500, audio.duration_ms
  end

  test "keeps short audio in one piece" do
    chunks = WavAudio.new(StringIO.new(wav([ 5, 1000 ]))).each_chunk.to_a

    assert_equal 1, chunks.size
    assert_equal [ 0, 5_000 ], [ chunks.first.starts_at_ms, chunks.first.ends_at_ms ]
    assert_equal 5_000, WavAudio.new(StringIO.new(chunks.first.data)).duration_ms
  end

  test "cuts long audio at the pause" do
    chunks = WavAudio.new(StringIO.new(wav([ 18, 1000 ], [ 1, 0 ], [ 20, 1000 ]))).each_chunk.to_a

    assert_equal 2, chunks.size
    assert_includes 18_000..19_000, chunks.first.ends_at_ms
    assert_equal chunks.first.ends_at_ms, chunks.second.starts_at_ms
    assert_equal 39_000, chunks.last.ends_at_ms
  end

  test "never makes a piece longer than 30 seconds" do
    chunks = WavAudio.new(StringIO.new(wav([ 95, 1000 ]))).each_chunk.to_a

    assert chunks.all? { |chunk| chunk.ends_at_ms - chunk.starts_at_ms <= 30_000 }
    assert_equal 95_000, chunks.last.ends_at_ms
  end

  test "leaves out silent pieces" do
    chunks = WavAudio.new(StringIO.new(wav([ 25, 1000 ], [ 40, 0 ], [ 5, 1000 ]))).each_chunk.to_a

    assert chunks.none? { |chunk| chunk.starts_at_ms >= 30_000 && chunk.ends_at_ms <= 60_000 }
    assert_equal 70_000, chunks.last.ends_at_ms
  end

  test "reads a file whose recorder stopped before writing its length" do
    bytes = wav([ 3, 1000 ])
    bytes[40, 4] = [ 0 ].pack("V")

    assert_equal 3_000, WavAudio.new(StringIO.new(bytes)).duration_ms
  end

  test "rejects files that aren't 16-bit mono PCM WAV" do
    stereo = wav([ 1, 1000 ]).tap { |bytes| bytes[22, 2] = [ 2 ].pack("v") }

    assert_raises(WavAudio::FormatError) { WavAudio.new(StringIO.new(+"ID3 not a wav file")) }
    assert_raises(WavAudio::FormatError) { WavAudio.new(StringIO.new(stereo)) }
  end
end
