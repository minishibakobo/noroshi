class ReedSolomonTest < Picotest::Test
  # What reedsolo computes for "hello world" in another field, and for "noroshi!" with 2 check bytes.
  OTHER = [165, 154, 154, 238].freeze
  NOROSHI = [83, 115].freeze

  def random(n)
    @seed = 18_000 * (@seed & 65_535) + (@seed >> 16)
    (@seed & 65_535) % n
  end

  def random_bytes(size)
    out = "\0" * size
    size.times { |i| out.setbyte(i, random(256)) }
    out
  end

  # +count+ different places in the word at +column+ of parts of +size+ bytes.
  def places(count, parts, size, column)
    out = []
    while out.size < count
      place = random(parts) * size + column
      out << place unless out.include?(place)
    end
    out
  end

  def setup
    @seed = 362_436_069
  end

  def test_the_check_bytes
    # as reedsolo for Python computes them
    [[{ first_root: 0 }, [69, 60, 23, 78]], [{}, [115, 37, 115, 79]], [{ polynomial: 0x187, first_root: 112 }, OTHER]].each do |field, check|
      word = ReedSolomon::Encoder.new(data: 11, check: 4, **field).encode("hello world")
      assert_equal "hello world", word.byteslice(0, 11)
      assert_equal check, word.bytes[11, 4]
    end
  end

  def test_words_across_parts
    # the bytes at the same place of the 8 parts
    word = ReedSolomon::Encoder.new(data: 8, check: 2).encode("noroshi!")
    assert_equal NOROSHI, word.bytes[8, 2]
    mixed = "xnxoxrxoxsxhxix!"
    both = ReedSolomon::Encoder.new(data: 8, check: 2).encode(mixed)
    assert_equal NOROSHI, [both.getbyte(17), both.getbyte(19)]
    assert_equal "", ReedSolomon::Encoder.new(data: 8, check: 2).encode("")
    assert_equal "", ReedSolomon::Decoder.new(data: 8, check: 2).decode("")
  end

  def test_as_many_errors_as_the_check_bytes_allow
    [[8, 2, {}], [8, 2, { first_root: 0 }], [5, 5, {}], [20, 7, { polynomial: 0x187, first_root: 112 }], [1, 1, {}], [1, 4, { first_root: 254 }]].each do |data, check, field|
      encoder = ReedSolomon::Encoder.new(data: data, check: check, **field)
      decoder = ReedSolomon::Decoder.new(data: data, check: check, **field)
      0.upto(check) do |known|
        bytes = random_bytes(data * 2)
        word = encoder.encode(bytes)
        lost = []
        2.times do |column|
          places(known + (check - known) / 2, data + check, 2, column).each_with_index do |place, i|
            word.setbyte(place, word.getbyte(place) ^ (1 + random(255)))
            lost << place if i < known
          end
        end
        assert(decoder.decode(word, lost) == bytes)
      end
    end
  end

  def test_places_that_are_lost_but_right
    bytes = random_bytes(8)
    word = ReedSolomon::Encoder.new(data: 8, check: 3).encode(bytes)
    decoder = ReedSolomon::Decoder.new(data: 8, check: 3)
    assert(decoder.decode(word, [0, 1, 2]) == bytes)
    # of too many known ones it does not matter as long as all are right
    assert(decoder.decode(word, [0, 1, 2, 3, 4]) == bytes)
    word.setbyte(5, word.getbyte(5) ^ 1)
    assert(decoder.decode(word, [5, 6, 10]) == bytes)
    assert(decoder.decode(word, [3]) == bytes)
    assert_nil decoder.decode(word, [0, 1, 2, 3])
    # with as many lost as check bytes another error makes another word, and nobody can know
    other = decoder.decode(word, [0, 1, 2])
    assert(other && other != bytes)
  end

  def test_too_many_errors_are_known_or_make_another_word
    encoder = ReedSolomon::Encoder.new(data: 10, check: 6)
    decoder = ReedSolomon::Decoder.new(data: 10, check: 6)
    unknown = 0
    100.times do
      word = encoder.encode(random_bytes(10))
      places(4, 16, 1, 0).each { |place| word.setbyte(place, word.getbyte(place) ^ (1 + random(255))) }
      got = decoder.decode(word)
      unknown += 1 if got.nil?
      # what it makes is a word, near the one that came
      assert_equal word.bytesize, encoder.encode(got).bytesize if got
      wrong = 0
      encoder.encode(got).bytes.each_with_index { |byte, i| wrong += 1 if byte != word.getbyte(i) } if got
      assert(wrong <= 3)
    end
    assert(unknown >= 95)
  end

  def test_one_word_that_cannot_be_read_is_enough
    word = ReedSolomon::Encoder.new(data: 2, check: 2).encode("abcdef")
    [0, 3].each { |place| word.setbyte(place, 0) }
    assert_nil ReedSolomon::Decoder.new(data: 2, check: 2).decode(word)
    assert_equal "abcdef", ReedSolomon::Decoder.new(data: 2, check: 2).decode(word, [0, 3])
  end

  def test_the_longest_words
    bytes = random_bytes(239)
    word = ReedSolomon::Encoder.new(data: 239, check: 16).encode(bytes)
    places(8, 255, 1, 0).each { |place| word.setbyte(place, word.getbyte(place) ^ 255) }
    assert(ReedSolomon::Decoder.new(data: 239, check: 16).decode(word) == bytes)
  end

  def test_uses_that_cannot_be_raise
    [{ data: 0, check: 2 }, { data: 2, check: 0 }, { data: 250, check: 6 }, { data: 8, check: 2, polynomial: 255 }, { data: 8, check: 2, polynomial: 512 },
     { data: 8, check: 2, first_root: -1 }, { data: 8, check: 2, first_root: 255 }].each do |settings|
      assert_raise(ArgumentError) { ReedSolomon::Encoder.new(**settings) }
      assert_raise(ArgumentError) { ReedSolomon::Decoder.new(**settings) }
    end
    assert_raise(ArgumentError) { ReedSolomon::Encoder.new(data: 8, check: 2).encode("x" * 9) }
    decoder = ReedSolomon::Decoder.new(data: 8, check: 2)
    assert_raise(ArgumentError) { decoder.decode("x" * 11) }
    [-1, 10].each { |place| assert_raise(ArgumentError) { decoder.decode("x" * 10, [place]) } }
  end

  def test_many_words_with_as_many_errors
    # some mistakes of the search for the wrong places show in one word of a hundred
    [[5, 5], [20, 7], [10, 6]].each do |data, check|
      encoder = ReedSolomon::Encoder.new(data: data, check: check)
      decoder = ReedSolomon::Decoder.new(data: data, check: check)
      wrong = 0
      0.upto(check) do |known|
        0.upto((check - known) / 2) do |unknown|
          25.times do
            bytes = random_bytes(data)
            word = encoder.encode(bytes)
            places = places(known + unknown, data + check, 1, 0)
            places.each { |place| word.setbyte(place, word.getbyte(place) ^ (1 + random(255))) }
            wrong += 1 if decoder.decode(word, places[0, known]) != bytes
          end
        end
      end
      assert_equal 0, wrong
    end
  end

  def test_the_ends_of_the_polynomials
    [256, 511].each { |polynomial| ReedSolomon::Encoder.new(data: 8, check: 2, polynomial: polynomial) }
  end
end
