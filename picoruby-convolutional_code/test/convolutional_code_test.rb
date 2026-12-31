class ConvolutionalCodeTest < Picotest::Test
  # Computed once; they show that nothing changed.
  BAD = [[185, 36_457], [192, 36_755]].freeze

  SENT = %w[111000100101111110011011111010101100 1110000101111110000110011100 11011000111110101000001000011100].freeze
  BITS = "\1\0\1\1\0\0\1\0\1\1\1\0"

  def random(n)
    @seed = 18_000 * (@seed & 65_535) + (@seed >> 16)
    (@seed & 65_535) % n
  end

  def random_bits(size)
    out = "\0" * size
    size.times { |i| out.setbyte(i, random(2)) }
    out
  end

  def digits(bits)
    out = ""
    bits.each_byte { |bit| out << bit.to_s }
    out
  end

  # +bits+ with those at +places+ turned over.
  def turned(bits, *places)
    out = bits + ""
    places.each { |place| out.setbyte(place, 1 - out.getbyte(place)) }
    out
  end

  def read(decoder, bits, size = 100_000)
    out = ""
    at = 0
    while at < bits.bytesize
      out << decoder.decode(bits.byteslice(at, size))
      at += size
    end
    out << decoder.finish
  end

  def setup
    @seed = 362_436_069
  end

  def test_the_bits_sent
    # as CommPy sends them, whose polynomials are written from the other end
    assert_equal SENT[0], digits(ConvolutionalCode::Encoder.new.encode(BITS))
    assert_equal SENT[1], digits(ConvolutionalCode::Encoder.new(constraint: 3, polynomials: [0o7, 0o5]).encode(BITS))
    assert_equal SENT[2], digits(ConvolutionalCode::Encoder.new(constraint: 5, polynomials: [0o23, 0o35]).encode(BITS))
    assert_equal "0" * 12, digits(ConvolutionalCode::Encoder.new.encode(""))
  end

  def test_bits_of_many_sizes_cut_anywhere_come_back
    [0, 1, 50, 89, 90, 91, 96, 146, 147, 500].each do |size|
      bits = random_bits(size)
      sent = ConvolutionalCode::Encoder.new.encode(bits)
      assert_equal (size + 6) * 2, sent.bytesize
      [1, 7, 1000].each { |piece| assert(read(ConvolutionalCode::Decoder.new, sent, piece) == bits + "\0" * 6) }
    end
  end

  def test_other_codes
    [[3, [0o7, 0o5]], [4, [0o17, 0o13]], [5, [0o23, 0o35]], [6, [0o53, 0o75]]].each do |constraint, polynomials|
      code = { constraint: constraint, polynomials: polynomials }
      bits = random_bits(300)
      sent = ConvolutionalCode::Encoder.new(**code).encode(bits)
      assert(read(ConvolutionalCode::Decoder.new(**code), turned(sent, 100, 300)) == bits + "\0" * (constraint - 1))
    end
  end

  def test_the_bits_come_56_at_a_time_and_96_behind
    decoder = ConvolutionalCode::Decoder.new
    sent = ConvolutionalCode::Encoder.new.encode(random_bits(300))
    assert_equal "", decoder.decode(sent.byteslice(0, 191))
    assert_equal 56, decoder.decode(sent.byteslice(191, 1)).bytesize
    assert_equal "", decoder.decode(sent.byteslice(192, 111))
    assert_equal 56, decoder.decode(sent.byteslice(303, 1)).bytesize
    assert_equal 40, decoder.finish.bytesize
    assert_equal "", decoder.finish
  end

  def test_4_wrong_bits_wherever_they_are
    # two ways differ in 10 bits or more, but near the start and the end, where the decoder does not
    # know the state of the encoder
    bits = random_bits(200)
    sent = ConvolutionalCode::Encoder.new.encode(bits)
    24.step(388, 40) do |at|
      assert(read(ConvolutionalCode::Decoder.new, turned(sent, at, at + 1, at + 2, at + 3)) == bits + "\0" * 6)
      assert(read(ConvolutionalCode::Decoder.new, turned(sent, at, at + 2, at + 5, at + 11)) == bits + "\0" * 6)
    end
    assert(read(ConvolutionalCode::Decoder.new, turned(sent, *Array.new(13) { |i| i * 30 })) == bits + "\0" * 6)
  end

  def test_wrong_bits_at_random
    back = [1, 3].map do |percent|
      whole = 0
      15.times do
        bits = random_bits(80)
        sent = ConvolutionalCode::Encoder.new.encode(bits)
        sent.bytesize.times { |i| sent.setbyte(i, 1 - sent.getbyte(i)) if random(100) < percent }
        whole += 1 if read(ConvolutionalCode::Decoder.new, sent) == bits + "\0" * 6
      end
      whole
    end
    assert_equal 15, back[0]
    assert(back[1] >= 13)
  end

  def test_a_first_bit_that_belongs_to_no_two
    bits = random_bits(150)
    sent = ConvolutionalCode::Encoder.new.encode(bits)
    ["\0", "\1"].each do |more|
      decoder = ConvolutionalCode::Decoder.new(skip: 1)
      2.times { assert(read(decoder, more + sent, 5) == bits + "\0" * 6) }
      assert_false read(ConvolutionalCode::Decoder.new, more + sent) == bits + "\0" * 6
    end
  end

  def test_a_decoder_that_begins_in_the_middle
    bits = random_bits(200)
    sent = ConvolutionalCode::Encoder.new.encode(bits)
    got = read(ConvolutionalCode::Decoder.new, sent.byteslice(100, 1000))
    assert_equal 156, got.bytesize
    # the first ones can be wrong, as what was before them is not known
    assert(got.byteslice(6, 200) == (bits + "\0" * 6).byteslice(56, 200))
  end

  def test_after_the_end_it_begins_anew
    decoder = ConvolutionalCode::Decoder.new
    decoder.decode(random_bits(333))
    decoder.finish
    bits = random_bits(100)
    assert(read(decoder, ConvolutionalCode::Encoder.new.encode(bits)) == bits + "\0" * 6)
  end

  def test_settings_that_cannot_work_raise
    [{ constraint: 2, polynomials: [3, 1] }, { constraint: 8 }, { polynomials: [0o171] }, { polynomials: [1, 2, 3] }, { polynomials: [0, 1] },
     { polynomials: [1, 128] }].each do |settings|
      assert_raise(ArgumentError) { ConvolutionalCode::Encoder.new(**settings) }
      assert_raise(ArgumentError) { ConvolutionalCode::Decoder.new(**settings) }
    end
    ConvolutionalCode::Encoder.new(polynomials: [1, 127])
    [-1, 2].each { |skip| assert_raise(ArgumentError) { ConvolutionalCode::Decoder.new(skip: skip) } }
  end

  def adler32(data)
    a = 1
    b = 0
    data.each_byte do |byte|
      a = (a + byte) % 65_521
      b = (b + a) % 65_521
    end
    [a, b]
  end

  def test_what_is_made_of_very_bad_bits
    [[7, [0o171, 0o133]], [3, [0o7, 0o5]]].each_with_index do |(constraint, polynomials), i|
      code = { constraint: constraint, polynomials: polynomials }
      sent = ConvolutionalCode::Encoder.new(**code).encode(random_bits(400))
      sent.bytesize.times { |j| sent.setbyte(j, 1 - sent.getbyte(j)) if random(100) < 15 }
      got = ""
      # ended at many places
      decoder = ConvolutionalCode::Decoder.new(**code)
      at = 0
      13.times do |j|
        got << read(decoder, sent.byteslice(at, 30 + j * 5))
        at += 30 + j * 5
      end
      assert_equal BAD[i], adler32(got)
    end
  end
end
