# What the page makes of the bytes of QR codes, also of those that are not from it.
class CodesTest < Picotest::Test
  # The bytes of a code: the message +number+, how many pieces are enough, and a piece.
  def code(enough, piece, number: 0) = "\0\x12\x34\0" + number.chr + enough.chr + piece

  # Whether a receiver still takes a good code after +bytes+.
  def goes_on(bytes)
    receiver = CodeReceiver.new
    bytes.each { |one| receiver.take(one) }
    receiver.take(code(1, "\0\0\1\0\2ok", number: 9))
  end

  def test_what_is_too_short_or_broken_is_passed_over
    [
      "\0", "\0\x12\x34\0\0\1", code(1, ""), code(1, "\0\0\1"),
      # a piece of one byte, that has no room for the size of the text
      code(1, "\0\0\1X"),
      # a size beyond the end
      code(1, "\0\0\1\0\7ok"), code(1, "\0\0\1\xFF\xFFok"),
      # a piece beyond the last, and no pieces at all
      code(1, "\0\5\2abcd"), code(1, "\0\0\0abcd"), code(0, "\0\0\1abcd"), code(9, "\0\0\2abcd")
    ].each do |bytes|
      receiver = CodeReceiver.new
      assert_equal nil, receiver.take(bytes)
      assert_equal "ok", goes_on([bytes])
    end
  end

  def test_pieces_of_different_sizes
    assert_equal "ok", goes_on([code(2, "\0\0\3abcd"), code(2, "\0\1\3ab"), code(2, "\0\2\3abc")])
    # another code took the number first
    receiver = CodeReceiver.new
    receiver.take(code(3, "\0\0\4ab"))
    receiver.take(code(2, "\0\0\3abc"))
    assert_equal "hi", receiver.take(code(1, "\0\0\1\0\2hi"))
  end

  def test_texts_come_through
    sender = CodeSender.new(0x1234)
    sender.version = 3
    decoder = QR::Decoder.new(margin: 4)
    receiver = CodeReceiver.new
    ["a", "のろし" * 30].each do |text|
      # without the first piece, which the others make up for
      codes = sender.encode(text).map { |dots| decoder.decode(dots) }
      codes = codes[1, codes.size] if codes.size > 1
      assert_equal [text], codes.map { |bytes| receiver.take(bytes) }.compact
    end
    assert_equal ["plain", nil, "x"], ["plain", "plain", "x"].map { |bytes| receiver.take(bytes) }
    assert_equal nil, receiver.take("")
  end

  def test_no_bytes_stop_it
    seed = 1
    receiver = CodeReceiver.new
    3000.times do
      bytes = "\0\0\0\0"
      (seed % 16).times do
        seed = 18000 * (seed & 65535) + (seed >> 16)
        # small numbers, as they are the likely ones to fit together
        bytes << (seed & (seed & 256 == 0 ? 3 : 255)).chr
      end
      seed = 18000 * (seed & 65535) + (seed >> 16)
      receiver.take(bytes)
    end
    assert_equal "ok", receiver.take("\0\xFF\xEE\0\0\1\0\0\1\0\2ok")
  end
end
