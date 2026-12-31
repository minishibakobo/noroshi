class NRZITest < Picotest::Test
  def bits(text)
    out = ""
    text.each_char { |c| out << (c == "1" ? "\1" : "\0") }
    out
  end

  def random_bits(size)
    seed = 362_436_069
    out = "\0" * size
    size.times do |i|
      seed = 18_000 * (seed & 65_535) + (seed >> 16)
      out.setbyte(i, seed & 1)
    end
    out
  end

  def test_a_0_changes_the_level_and_a_1_keeps_it
    assert_equal bits("0000001"), NRZI::Encoder.new.encode(bits("0111110"))
    assert_equal bits("0111110"), NRZI::Decoder.new.decode(bits("0000001"))
    assert_equal bits("010"), NRZI::Encoder.new.encode(bits("000"))
    assert_equal bits("111"), NRZI::Encoder.new.encode(bits("111"))
  end

  def test_bits_cut_anywhere_come_back
    sent = random_bits(1000)
    [1, 2, 7, 333].each do |size|
      encoder = NRZI::Encoder.new
      decoder = NRZI::Decoder.new
      levels = ""
      got = ""
      at = 0
      while at < sent.bytesize
        piece = encoder.encode(sent.byteslice(at, size)) + encoder.encode("")
        levels << piece
        got << decoder.decode(piece) << decoder.decode("")
        at += size
      end
      assert(levels == NRZI::Encoder.new.encode(sent))
      assert(got == sent)
    end
  end

  def test_the_levels_turned_over_are_the_same_bits_after_the_first
    levels = NRZI::Encoder.new.encode(bits("0110100111"))
    levels.bytesize.times { |i| levels.setbyte(i, 1 - levels.getbyte(i)) }
    assert_equal bits("1110100111"), NRZI::Decoder.new.decode(levels)
  end

  def test_a_wrong_level_makes_two_wrong_bits
    levels = NRZI::Encoder.new.encode(bits("1111111"))
    levels.setbyte(3, 0)
    assert_equal bits("1110011"), NRZI::Decoder.new.decode(levels)
  end
end
