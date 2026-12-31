class SequenceTest < Picotest::Test
  # +count+ messages of one sender, "0", "1" and so on.
  def messages(count, session: 7)
    encoder = Sequence::Encoder.new(session: session)
    Array.new(count) { |i| encoder.encode(i.to_s) }
  end

  def message(session, number, text = "a") = (session >> 8).chr + (session & 255).chr + (number >> 8).chr + (number & 255).chr + text

  def test_what_stands_before_a_message
    encoder = Sequence::Encoder.new(session: 0x1234)
    assert_equal "\x12\x34\0\0hello", encoder.encode("hello")
    assert_equal "\x12\x34\0\1", encoder.encode("")
    text = "hello"
    encoder.encode(text)
    assert_equal "hello", text
  end

  def test_each_message_comes_once
    decoder = Sequence::Decoder.new
    assert_equal nil, decoder.number
    all = messages(5)
    assert_equal %w[0 1 2 3 4], all.map { |bytes| decoder.decode(bytes) }
    assert_equal 4, decoder.number
    3.times { all.each { |bytes| assert_equal nil, decoder.decode(bytes) } }
    assert_equal 4, decoder.number
    assert_equal [], decoder.missing
  end

  def test_the_same_text_sent_again_is_new
    encoder = Sequence::Encoder.new(session: 1)
    decoder = Sequence::Decoder.new
    assert_equal %w[a a], Array.new(2) { decoder.decode(encoder.encode("a")) }
  end

  def test_what_is_missing_may_come_later
    decoder = Sequence::Decoder.new
    all = messages(6)
    assert_equal [], decoder.missing
    assert_equal "2", decoder.decode(all[2])
    assert_equal [0, 1], decoder.missing
    assert_equal "5", decoder.decode(all[5])
    assert_equal [0, 1, 3, 4], decoder.missing
    assert_equal "1", decoder.decode(all[1])
    assert_equal 1, decoder.number
    assert_equal [0, 3, 4], decoder.missing
    assert_equal nil, decoder.decode(all[1])
    assert_equal nil, decoder.decode(all[2])
    assert_equal %w[0 3 4], [0, 3, 4].map { |i| decoder.decode(all[i]) }
    assert_equal [], decoder.missing
  end

  def test_whether_a_message_was_seen
    decoder = Sequence::Decoder.new
    all = messages(3)
    assert_false decoder.seen?(all[0])
    decoder.decode(all[1])
    assert_equal [false, true, false], all.map { |bytes| decoder.seen?(bytes) }
    # to ask changes nothing, and the number is enough
    assert_equal "0", decoder.decode(all[0])
    assert(decoder.seen?(all[0].byteslice(0, 4)))
    assert_false decoder.seen?(all[0].byteslice(0, 3))
    assert_false decoder.seen?(message(8, 0))
  end

  def test_another_sender
    decoder = Sequence::Decoder.new
    messages(3).each { |bytes| decoder.decode(bytes) }
    # it counts from 0 again
    assert_equal "0", decoder.decode(messages(1, session: 8)[0])
    assert_equal 0, decoder.number
    assert_equal [], decoder.missing
    assert_equal "x", decoder.decode(message(8, 2, "x"))
    assert_equal [1], decoder.missing
    # both bytes of the session count
    assert_equal "y", decoder.decode(message(8 + 256, 2, "y"))
  end

  def test_what_is_no_message
    decoder = Sequence::Decoder.new
    ["", "a", "abc"].each { |bytes| assert_equal nil, decoder.decode(bytes) }
    assert_equal nil, decoder.number
    assert_equal "", decoder.decode("\0\0\0\0")
  end

  def test_the_window
    decoder = Sequence::Decoder.new(window: 4)
    assert_equal "a", decoder.decode(message(1, 0))
    assert_equal "a", decoder.decode(message(1, 5))
    # 1 is too old to be known, and 2 is not
    assert_equal [2, 3, 4], decoder.missing
    assert_equal nil, decoder.decode(message(1, 1))
    assert_equal "a", decoder.decode(message(1, 2))
    # the place of 2 is that of 6, and the place of 5 that of 9
    assert_equal "a", decoder.decode(message(1, 7))
    assert_equal [4, 6], decoder.missing
    assert_equal "a", decoder.decode(message(1, 6))
    assert_equal nil, decoder.decode(message(1, 5))
    assert_equal "a", decoder.decode(message(1, 300))
    assert_equal [297, 298, 299], decoder.missing
    assert_equal "a", decoder.decode(message(1, 301))
    assert_equal nil, decoder.decode(message(1, 300))
    assert_equal nil, decoder.decode(message(1, 297))

    # two at once are left out, and their places had a 1
    decoder = Sequence::Decoder.new(window: 4)
    [0, 1, 2, 3, 6].each { |number| decoder.decode(message(1, number)) }
    assert_equal [4, 5], decoder.missing

    decoder = Sequence::Decoder.new(window: 1)
    assert_equal ["a", nil, "a", nil], [3, 3, 4, 3].map { |number| decoder.decode(message(1, number)) }
    assert_equal [], decoder.missing
  end

  def test_the_window_left_out_is_256
    decoder = Sequence::Decoder.new
    decoder.decode(message(1, 300))
    assert_equal 255, decoder.missing.size
    assert_equal 45, decoder.missing[0]
    assert(decoder.seen?(message(1, 44)))
  end

  def test_after_the_last_number_comes_the_next_session
    encoder = Sequence::Encoder.new(session: 65_535)
    65_535.times { encoder.encode("") }
    assert_equal "\xFF\xFF\xFF\xFFa", encoder.encode("a")
    assert_equal "\0\0\0\0b", encoder.encode("b")
    assert_equal "\0\0\0\1c", encoder.encode("c")
    encoder = Sequence::Encoder.new(session: 300)
    65_536.times { encoder.encode("") }
    assert_equal "\x01\x2D\0\0d", encoder.encode("d")
  end

  def test_settings_out_of_range
    [-1, 65_536].each { |session| assert_raise(ArgumentError) { Sequence::Encoder.new(session: session) } }
    [0, 65_537].each { |window| assert_raise(ArgumentError) { Sequence::Decoder.new(window: window) } }
    assert_equal "\0\0\0\0", Sequence::Encoder.new(session: 0).encode("")
    assert_equal "a", Sequence::Decoder.new(window: 65_536).decode(message(1, 65_535))
  end
end
