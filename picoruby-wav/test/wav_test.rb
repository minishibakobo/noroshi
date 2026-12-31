class WAVTest < Picotest::Test
  # An io over a String. +step+ is the most one read returns.
  class Memory
    attr_reader :data

    def initialize(data = "", step: 1_000_000)
      @data = data
      @step = step
      @at = 0
    end

    def read(size)
      return nil if @at >= @data.bytesize

      size = @step if size > @step
      part = @data.byteslice(@at, size)
      @at += part.bytesize
      part
    end

    def write(string)
      head = @data.byteslice(0, @at)
      tail = @data.byteslice(@at + string.bytesize, @data.bytesize)
      @data = head + string + (tail || "")
      @at += string.bytesize
      string.bytesize
    end

    def seek(at)
      @at = at
      0
    end
  end

  # +value+ as +size+ little-endian bytes.
  def le(value, size)
    out = "\0" * size
    size.times { |i| out.setbyte(i, (value >> (8 * i)) & 255) }
    out
  end

  def chunk(id, data)
    id + le(data.bytesize, 4) + data + "\0" * (data.bytesize & 1)
  end

  def format(tag: 1, channels: 1, rate: 8000, bits: 16, more: "")
    chunk("fmt ", le(tag, 2) + le(channels, 2) + le(rate, 4) + le(rate * channels * bits / 8, 4) +
                  le(channels * bits / 8, 2) + le(bits, 2) + more)
  end

  def wave(*chunks)
    body = "WAVE" + chunks.join("")
    "RIFF" + le(body.bytesize, 4) + body
  end

  def read_all(io, samples)
    reader = WAV::Reader.new(io)
    pcm = ""
    while part = reader.read(samples)
      pcm << part
    end
    pcm
  end

  # What FormatError says of +data+.
  def refusal(data)
    WAV::Reader.new(Memory.new(data))
    "read"
  rescue WAV::FormatError => e
    e.message
  end

  def test_the_bytes_written
    io = Memory.new
    writer = WAV::Writer.new(io, sample_rate: 8000)
    assert_equal 4, writer.write("abcd")
    assert_equal 2, writer.write("ef")
    writer.close
    assert(io.data == wave(format, chunk("data", "abcdef")))
  end

  def test_close_twice_writes_once_and_write_after_it_raises
    io = Memory.new
    writer = WAV::Writer.new(io, sample_rate: 8000)
    writer.close
    before = io.data
    writer.close
    assert(io.data == before)
    assert_raise(IOError) { writer.write("ab") }
  end

  def test_an_odd_number_of_bytes_is_padded
    io = Memory.new
    writer = WAV::Writer.new(io, sample_rate: 8000)
    writer.write("abc")
    writer.close
    assert(io.data == wave(format, chunk("data", "abc")))
  end

  def test_reads_in_pieces_and_then_nil
    reader = WAV::Reader.new(Memory.new(wave(format(rate: 44100), chunk("data", "abcdefghij"))))
    assert_equal 44100, reader.sample_rate
    assert_equal "abcdef", reader.read(3)
    assert_equal "ghij", reader.read(3)
    assert_nil reader.read(3)
    assert_nil reader.read(3)
  end

  def test_an_io_that_returns_less_than_asked
    assert_equal "abcdefghij", read_all(Memory.new(wave(format, chunk("data", "abcdefghij")), step: 3), 4)
  end

  def test_unknown_chunks_are_skipped
    data = wave(chunk("LIST", "x" * 700), format(more: "\0\0"), chunk("odd ", "xyz"), chunk("data", "abcd"), chunk("tail", "zz"))
    assert_equal "abcd", read_all(Memory.new(data), 512)
  end

  def test_a_file_cut_short_gives_what_it_has
    whole = wave(format, chunk("data", "abcdefghij"))
    assert_equal "abcdef", read_all(Memory.new(whole.byteslice(0, whole.bytesize - 3)), 2)
  end

  def test_a_length_the_recorder_did_not_know_reads_to_the_end
    data = wave(format, "data" + "\xFF\xFF\xFF\xFF" + "abcdef")
    assert_equal "abcdef", read_all(Memory.new(data), 512)
  end

  def test_other_formats_are_refused_by_name
    note = "; only format 1 (PCM), 1 channel, 16 bits is read"
    assert_equal "format 1, 2 channels, 16 bits#{note}", refusal(wave(format(channels: 2), chunk("data", "abcd")))
    assert_equal "format 1, 1 channels, 8 bits#{note}", refusal(wave(format(bits: 8), chunk("data", "abcd")))
    assert_equal "format 3, 1 channels, 32 bits#{note}", refusal(wave(format(tag: 3, bits: 32), chunk("data", "abcd")))
  end

  def test_files_that_are_not_wav_are_refused
    whole = wave(format, chunk("data", "abcd"))
    assert_equal "not a RIFF WAVE file", refusal("")
    assert_equal "not a RIFF WAVE file", refusal("RIFF\0\0\0\0AVI LIST")
    assert_equal "no data chunk", refusal(wave(format))
    assert_equal "no fmt chunk before the data chunk", refusal(wave(chunk("data", "abcd"), format))
    assert_equal "the file ends in its fmt chunk", refusal(whole.byteslice(0, 30))
    assert_equal "fmt chunk of 4 bytes", refusal(wave(chunk("fmt ", "abcd")))
  end

  def test_the_header_before_any_sample
    io = Memory.new
    WAV::Writer.new(io, sample_rate: 8000)
    assert(io.data == wave(format, chunk("data", "")))
  end

  def test_close_twice_pads_once
    io = Memory.new
    writer = WAV::Writer.new(io, sample_rate: 8000)
    writer.write("abc")
    2.times { writer.close }
    assert(io.data == wave(format, chunk("data", "abc")))
  end

  def test_the_number_of_samples_to_read
    reader = WAV::Reader.new(Memory.new(wave(format, chunk("data", "abcd"))))
    assert_raise(ArgumentError) { reader.read(0) }
    assert_equal "ab", reader.read(1)
  end

  def test_chunks_around_the_size_of_a_piece_are_skipped
    [255, 256, 257, 512].each do |size|
      assert_equal "abcd", read_all(Memory.new(wave(chunk("LIST", "x" * size), format, chunk("data", "abcd"))), 512)
    end
  end

  def test_a_file_that_ends_in_an_unknown_chunk
    whole = wave(format, chunk("LIST", "x" * 300))
    assert_equal "no data chunk", refusal(whole.byteslice(0, whole.bytesize - 10))
  end

  def test_numbers_beyond_30_bits
    [["\x02\x01\x00\x3F", 0x3F000102], ["\x00\x00\x00\x40", 0x3FFFFFFF], ["\xFF\xFF\xFF\xFF", 0x3FFFFFFF]].each do |rate, read|
      fmt = "fmt " + le(16, 4) + le(1, 2) + le(1, 2) + rate + le(0, 4) + le(2, 2) + le(16, 2)
      assert_equal read, WAV::Reader.new(Memory.new(wave(fmt, chunk("data", "ab")))).sample_rate
    end
  end
end
