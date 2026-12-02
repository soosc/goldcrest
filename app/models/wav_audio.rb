# Reads 16-bit mono PCM WAV, the format the desktop app records, and cuts it into short pieces at pauses. Each piece is
# transcribed on its own and keeps its place in time, and pieces with nothing louder than silence are left out.
class WavAudio
  class FormatError < StandardError; end

  Chunk = Data.define(:starts_at_ms, :ends_at_ms, :data)

  FRAME_MS = 100
  # About -44 dBFS. A piece with no frame louder than this is treated as silence and never sent for transcription.
  SILENCE_RMS = 200
  HEADER_FORMAT = "a4Va4a4VvvVVvva4V".freeze
  PCM = 1
  EXTENSIBLE = 0xFFFE

  attr_reader :sample_rate, :data_size

  def self.build(pcm, sample_rate:)
    header = [ "RIFF", 36 + pcm.bytesize, "WAVE", "fmt ", 16, PCM, 1, sample_rate, sample_rate * 2, 2, 16, "data", pcm.bytesize ]
    header.pack(HEADER_FORMAT) + pcm
  end

  def initialize(io)
    @io = io
    @io.binmode
    read_header
  end

  def duration_ms
    data_size * 1000 / (sample_rate * 2)
  end

  def each_chunk(min_ms: 10_000, max_ms: 30_000)
    return enum_for(:each_chunk, min_ms:, max_ms:) unless block_given?

    levels = frame_levels
    start = 0
    while start < levels.size
      finish = cut_after(levels, start, min_ms / FRAME_MS, max_ms / FRAME_MS)
      yield chunk(start, finish) if levels[start...finish].max >= SILENCE_RMS
      start = finish
    end
  end

  private
    def frame_bytes
      sample_rate * FRAME_MS / 1000 * 2
    end

    def frame_levels
      @io.seek(@data_offset)
      remaining = data_size
      levels = []
      while remaining.positive? && (bytes = @io.read([ frame_bytes, remaining ].min))
        remaining -= bytes.bytesize
        samples = bytes.unpack("s<*")
        levels << (samples.empty? ? 0 : Math.sqrt(samples.sum { |sample| sample * sample }.fdiv(samples.size)))
      end
      levels
    end

    # Ends a piece at the quietest frame between its minimum and maximum length, so cuts land in pauses, not mid-word.
    def cut_after(levels, start, min_frames, max_frames)
      return levels.size if levels.size - start <= max_frames

      ((start + min_frames)...(start + max_frames)).min_by { |index| levels[index] } + 1
    end

    def chunk(start, finish)
      offset = start * frame_bytes
      @io.seek(@data_offset + offset)
      pcm = @io.read([ (finish - start) * frame_bytes, data_size - offset ].min)
      Chunk.new(starts_at_ms: start * FRAME_MS, ends_at_ms: [ finish * FRAME_MS, duration_ms ].min, data: self.class.build(pcm, sample_rate:))
    end

    def read_header
      riff, _size, wave = @io.read(12)&.unpack("a4Va4")
      raise FormatError, "isn't a WAV file" unless riff == "RIFF" && wave == "WAVE"

      loop do
        id, size = @io.read(8)&.unpack("a4V")
        raise FormatError, "has no audio data" if size.nil?
        return read_data(size) if id == "data"

        read_chunk(id, size)
      end
    end

    # Reads the format chunk and skips any other, such as the LIST chunk some recorders add. Chunks are padded to an
    # even length.
    def read_chunk(id, size)
      id == "fmt " ? read_format(@io.read(size)) : @io.seek(size, IO::SEEK_CUR)
      @io.seek(1, IO::SEEK_CUR) if size.odd?
    end

    def read_format(bytes)
      format, channels, rate, _byte_rate, _block_align, bits = bytes.to_s.unpack("vvVVvv")
      raise FormatError, "isn't 16-bit mono PCM" unless format.in?([ PCM, EXTENSIBLE ]) && channels == 1 && bits == 16
      raise FormatError, "has no sample rate" unless rate.to_i.positive?

      @sample_rate = rate
    end

    # A recorder that stopped mid-write can leave the size as 0 or larger than the file, so it's capped at what's there.
    def read_data(size)
      raise FormatError, "has audio data before its format" unless sample_rate

      @data_offset = @io.pos
      available = @io.size - @data_offset
      @data_size = size.zero? ? available : [ size, available ].min
    end
end
