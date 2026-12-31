class HDLCTest < Picotest::Test
  FLAG = "\0\1\1\1\1\1\1\0"

  # Marsaglia's multiply-with-carry: the same numbers on every VM.
  def random(n)
    @seed = 18000 * (@seed & 65535) + (@seed >> 16)
    (@seed & 65535) % n
  end

  def random_message(size)
    message = "\0" * size
    i = 0
    while i < size
      message.setbyte(i, random(256))
      i += 1
    end
    message
  end

  def bits(text)
    out = ""
    text.each_char { |c| out << (c == "1" ? "\1" : "\0") if c != " " }
    out
  end

  # The bits of +bits+ other than the one at +at+, which is turned over.
  def turned(bits, at)
    out = bits + ""
    out.setbyte(at, 1 - out.getbyte(at))
    out
  end

  def setup
    @seed = 362436069
    @encoder = HDLC::Encoder.new
    @single = HDLC::Encoder.new(head: 1, tail: 1)
    @decoder = HDLC::Decoder.new
  end

  def test_check_value_of_the_catalogue
    assert_equal 0x906E, HDLCKernel.crc("123456789", 9)
    assert_equal 0x34BD, HDLCKernel.crc("hello", 5)
  end

  def test_the_sample_of_hello
    sample = bits("01111110 00010110 10100110 00110110 00110110 11110110 10111101 00101100 01111110")
    assert(@single.encode("hello") == sample)
    assert_equal ["hello"], @decoder.decode(sample)
  end

  def test_flags_are_four_before_and_two_after
    one = @single.encode("hello")
    assert(@encoder.encode("hello") == FLAG * 3 + one + FLAG)
  end

  def test_random_messages_cut_anywhere_come_back
    wrong = 0
    200.times do
      sent = [random_message(1 + random(40)), random_message(1 + random(40))]
      stream = @encoder.encode(sent[0]) + @encoder.encode(sent[1])
      got = []
      at = 0
      while at < stream.bytesize
        size = 1 + random(30)
        got += @decoder.decode(stream.byteslice(at, size))
        at += size
      end
      wrong += 1 if got != sent
    end
    assert_equal 0, wrong
    assert_equal 0, @decoder.dropped
  end

  def test_every_size_up_to_the_largest_comes_back
    wrong = 0
    1.upto(256) do |size|
      message = random_message(size)
      wrong += 1 if @decoder.decode(@encoder.encode(message)) != [message]
    end
    assert_equal 0, wrong
  end

  def test_messages_of_0xff_and_of_0_come_back
    [255, 0].each do |byte|
      message = "\0" * 64
      i = 0
      while i < 64
        message.setbyte(i, byte)
        i += 1
      end
      assert(@decoder.decode(@encoder.encode(message)) == [message])
    end
  end

  def test_text_comes_back_as_text
    assert_equal ["糸電話"], @decoder.decode(@encoder.encode("糸電話"))
  end

  def test_one_flag_between_two_frames_is_enough
    first = @single.encode("one")
    second = @single.encode("two")
    assert_equal ["one", "two"], @decoder.decode(first + second.byteslice(8, second.bytesize - 8))
  end

  def test_flags_that_share_their_0_are_no_frame
    shared = bits("0111111 0111111 0111111")
    assert_equal ["hello"], @decoder.decode(shared + @encoder.encode("hello"))
    assert_equal 0, @decoder.dropped
  end

  def test_an_idle_line_is_no_frame
    @decoder.decode(@encoder.encode("hello") + "\1" * 50 + "\0" * 50 + FLAG * 10 + "\1" * 50)
    assert_equal 0, @decoder.dropped
  end

  def test_encode_raises_for_an_empty_message
    assert_raise(ArgumentError) { @encoder.encode("") }
  end

  def test_an_encoder_sends_one_frame_after_another
    assert_equal ["one", "two"], @decoder.decode(@encoder.encode("one") + @encoder.encode("two"))
  end

  def test_settings_that_cannot_work_raise
    assert_raise(ArgumentError) { HDLC::Encoder.new(head: 0) }
    assert_raise(ArgumentError) { HDLC::Encoder.new(tail: 0) }
    assert_raise(ArgumentError) { HDLC::Decoder.new(max_size: 0) }
  end

  def test_a_wrong_bit_drops_the_frame_and_the_next_one_comes
    good = @single.encode("hello")
    assert_equal [], @decoder.decode(turned(good, 12))
    assert_equal 1, @decoder.dropped
    assert_equal ["hello"], @decoder.decode(good)
    assert_equal 1, @decoder.dropped
  end

  def test_no_single_wrong_bit_gives_a_wrong_message
    good = @single.encode("hello")
    wrong = 0
    good.bytesize.times do |at|
      got = HDLC::Decoder.new.decode(turned(good, at))
      wrong += 1 if got != [] && got != ["hello"]
    end
    assert_equal 0, wrong
  end

  def test_a_frame_of_no_whole_bytes_is_dropped
    good = @single.encode("hello")
    @decoder.decode(good.byteslice(0, 40) + good.byteslice(41, good.bytesize - 41))
    assert_equal 1, @decoder.dropped
    # the last bit of the check value, a 0, is missing: the 0 of the flag would pass for it
    @decoder.decode(good.byteslice(0, 63) + FLAG)
    assert_equal 2, @decoder.dropped
  end

  def test_a_frame_too_short_for_a_message_is_dropped
    @decoder.decode(FLAG + bits("10101010 01010101") + FLAG)
    assert_equal 1, @decoder.dropped
  end

  def test_a_frame_that_is_too_long_is_dropped_once_and_the_next_one_comes
    decoder = HDLC::Decoder.new(max_size: 5)
    assert_equal [], decoder.decode(@encoder.encode("hello!") + @encoder.encode("a much longer message"))
    assert_equal 2, decoder.dropped
    assert_equal ["hello"], decoder.decode(@encoder.encode("hello"))
  end

  def test_seven_1s_drop_the_frame
    good = @single.encode("hello")
    assert_equal ["hello"], @decoder.decode(good.byteslice(0, 30) + "\1" * 20 + good)
    assert_equal 1, @decoder.dropped
  end

  def test_the_largest_message_by_default_has_256_bytes
    assert_equal [], @decoder.decode(@encoder.encode("x" * 257))
    assert_equal 1, @decoder.dropped
  end

  def test_the_smallest_max_size
    assert_equal ["a"], HDLC::Decoder.new(max_size: 1).decode(@encoder.encode("ab") + @encoder.encode("a"))
  end

  def test_a_frame_with_a_check_value_alone_is_dropped
    # 0 is the check value of nothing
    assert_equal [], @decoder.decode(FLAG + "\0" * 16 + FLAG)
    assert_equal 1, @decoder.dropped
  end

  def test_what_is_long_enough_to_count_as_a_frame
    # a bit between two flags
    @decoder.decode(FLAG + "\0" + FLAG)
    assert_equal 1, @decoder.dropped
    # seven 1s, one and two bits after a flag
    @decoder.decode("\0" + "\1" * 7)
    assert_equal 1, @decoder.dropped
    @decoder.decode(FLAG + "\0\0" + "\1" * 7)
    assert_equal 2, @decoder.dropped
  end

  def test_numbers_of_four_bytes
    assert_equal 0x04030201, HDLCKernel.size_at("\x01\x02\x03\x04", 0)
    # the size of the largest message, in the state
    assert_equal 0x020304, HDLCKernel.size_at(HDLCKernel.init(0x020304, false), 9)
  end

  def test_one_wrong_bit_is_put_right
    message = random_message(10)
    frame = @single.encode(message)
    plain = HDLC::Decoder.new
    repairing = HDLC::Decoder.new(repair: true)
    right = 0
    # 1s that make a run of five or end one change how many bits there are, which is not made up for
    (8...frame.bytesize - 8).each do |at|
      sent = turned(frame, at)
      assert_equal [], plain.decode(sent)
      got = repairing.decode(sent)
      assert(got == [message] || got == [])
      right += 1 if got == [message]
    end
    assert_equal right, repairing.repaired
    # one that makes a flag in the middle breaks two
    assert(repairing.dropped >= frame.bytesize - 16 - right)
    assert(right > (frame.bytesize - 16) * 7 / 10)
    assert_equal 0, plain.repaired
  end

  def test_every_place_of_a_wrong_bit
    # as the kernel sees it, after the 0s that were put in are gone
    message = "\x55" * 12
    frame = @single.encode(message)
    # no run of five 1s in the message and none in what a turned bit makes of it
    decoder = HDLC::Decoder.new(repair: true)
    96.times do |i|
      assert_equal [message], decoder.decode(turned(frame, 8 + i))
    end
    assert_equal [96, 0], [decoder.repaired, decoder.dropped]
    # so are those of the check value
    16.times { |i| assert_equal [message], decoder.decode(turned(frame, 104 + i)) }
    assert_equal 112, decoder.repaired
    # and right frames are not touched
    assert_equal [message], decoder.decode(frame)
    assert_equal 112, decoder.repaired
  end

  def test_two_wrong_bits_are_dropped
    message = "\x55" * 12
    frame = @single.encode(message)
    decoder = HDLC::Decoder.new(repair: true)
    20.times { |i| assert_equal [], decoder.decode(turned(turned(frame, 10 + i), 50 + i)) }
    assert_equal [0, 20], [decoder.repaired, decoder.dropped]
  end

  def test_the_largest_message_with_repair
    # up to here every wrong bit changes the check value in its own way
    decoder = HDLC::Decoder.new(max_size: 4000, repair: true)
    message = "\x55" * 4000
    frame = @single.encode(message)
    assert([message] == decoder.decode(turned(frame, 8)))
    assert([message] == decoder.decode(turned(frame, 8 + 16_001)))
    assert_raise(ArgumentError) { HDLC::Decoder.new(max_size: 4001, repair: true) }
    HDLC::Decoder.new(max_size: 4001)
  end
end
