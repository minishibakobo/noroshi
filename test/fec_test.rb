# Documents through bad ways with codes that correct errors. fec.rb counts how bad they may get.
class FecTest < Picotest::Test
  # The number of documents of 128 bytes out of +count+ that come out whole. None comes out changed.
  def whole(protocol, medium, count, **way)
    link = DocumentLink.new(Noroshi[protocol], medium, **way)
    messages = Messages.new
    whole = 0
    count.times do
      document = messages.next(128)
      got = link.deliver(document)
      whole += 1 if got == document
      assert(got.nil? || got == document)
    end
    whole
  end

  def test_without_errors_all_ways_work
    [:itodenwa, :itodenwa_code, :itodenwa_recovery, :itodenwa_both].each { |protocol| assert_equal 1, whole(protocol, :bits, 1) }
  end

  def test_bits_that_change_here_and_there
    assert_equal 0, whole(:itodenwa, :bits, 5, flip: 100)
    assert_equal 5, whole(:itodenwa_code, :bits, 5, flip: 100)
  end

  def test_two_seconds_of_nonsense
    assert_equal 0, whole(:itodenwa, :bits, 5, burst: 200)
    assert_equal 5, whole(:itodenwa_both, :bits, 5, burst: 200, flip: 100)
  end

  def test_a_bit_that_is_missing
    # the code goes on with the other decoder, and the frame on which the bit was lost is made up for
    assert(whole(:itodenwa_both, :bits, 5, drop: 5) >= 4)
  end

  def test_any_two_frames_may_be_lost
    bytes = Messages.new.next(128)
    pieces = Fragment::Splitter.new(size: 16).split(ReedSolomon::Encoder.new(data: 8, check: 2).encode(bytes))
    assert_equal 10, pieces.size
    10.times do |a|
      (a + 1).upto(9) do |b|
        joiner = Fragment::Joiner.new
        pieces.each_with_index { |piece, i| joiner.join(piece) if i != a && i != b }
        assert_equal [a, b], joiner.missing
        assert(ReedSolomon::Decoder.new(data: 8, check: 2).decode(joiner.incomplete, joiner.lost) == bytes)
      end
    end
  end

  def test_sound_with_noise_and_two_seconds_of_silence
    assert_equal 1, whole(:itodenwa_both, :sound, 1, noise: 12_000, gap_ms: 2000, gap_every_ms: 25_000, seed: 3)
  end

  def test_why_frames_are_lost
    sent = HDLC::Encoder.new.encode("hello, hello")
    size = sent.bytesize
    assert_equal :one, BitErrors.kind(sent, turned(sent, 40))
    assert_equal :scattered, BitErrors.kind(sent, turned(sent, 40, 80))
    assert_equal :burst, BitErrors.kind(sent, turned(sent, 40, 41, 44, 45, 47))
    assert_equal :slip, BitErrors.kind(sent, sent.byteslice(0, 60) + sent.byteslice(61, size))
    assert_equal :slip, BitErrors.kind(sent, sent.byteslice(0, 60) + "\1\0\1" + sent.byteslice(60, size))
    assert_equal :gone, BitErrors.kind(sent, "")
  end

  def turned(bits, *places)
    out = bits + ""
    places.each { |place| out.setbyte(place, 1 - out.getbyte(place)) }
    out
  end
end
