class FragmentTest < Picotest::Test
  # What a new joiner returns for each of +pieces+.
  def join(pieces, joiner = Fragment::Joiner.new)
    pieces.map { |piece| joiner.join(piece) }
  end

  def test_the_pieces
    splitter = Fragment::Splitter.new(size: 3)
    assert_equal ["\0\0\3abc", "\0\1\3def", "\0\2\3g"], splitter.split("abcdefg")
    # the next message has the next number
    assert_equal ["\1\0\1abc"], splitter.split("abc")
  end

  def test_pieces_in_any_order
    pieces = Fragment::Splitter.new(size: 3).split("abcdefg")
    assert_equal [nil, nil, "abcdefg"], join(pieces)
    assert_equal [nil, nil, "abcdefg"], join([pieces[2], pieces[0], pieces[1]])
    # one that comes twice
    assert_equal [nil, nil, nil, "abcdefg"], join([pieces[0], pieces[0], pieces[2], pieces[1]])
  end

  def test_what_is_missing
    pieces = Fragment::Splitter.new(size: 3).split("abcdefghij")
    joiner = Fragment::Joiner.new
    assert_equal [[], "", []], [joiner.missing, joiner.incomplete, joiner.lost]
    joiner.join(pieces[1])
    assert_equal [0, 2, 3], joiner.missing
    joiner.join(pieces[3])
    assert_equal [[0, 2], "\0\0\0def\0\0\0j", [0, 1, 2, 6, 7, 8]], [joiner.missing, joiner.incomplete, joiner.lost]
    joiner.join(pieces[0])
    assert_equal "abcdefghij", joiner.join(pieces[2])
    assert_equal [[], "abcdefghij", []], [joiner.missing, joiner.incomplete, joiner.lost]
  end

  def test_another_message_begins
    splitter = Fragment::Splitter.new(size: 3)
    first = splitter.split("abcdef")
    second = splitter.split("ghijkl")
    joiner = Fragment::Joiner.new
    assert_equal [nil, nil, "ghijkl"], join([first[0], second[0], second[1]], joiner)
    # the rest of the first one does not make it whole
    assert_nil joiner.join(first[1])
    assert_equal [0], joiner.missing
    # the same number, but of another count
    assert_equal ["x"], join(["\0\0\1x"], joiner)
  end

  def test_numbers_go_round
    splitter = Fragment::Splitter.new(size: 1)
    256.times { |i| assert_equal i, splitter.split("x")[0].getbyte(0) }
    assert_equal 0, splitter.split("x")[0].getbyte(0)
  end

  def test_255_pieces_and_no_more
    splitter = Fragment::Splitter.new(size: 2)
    pieces = splitter.split("ab" * 254 + "c")
    assert_equal 255, pieces.size
    assert_equal "ab" * 254 + "c", join(pieces)[-1]
    assert_raise(ArgumentError) { splitter.split("ab" * 255 + "c") }
    assert_raise(ArgumentError) { splitter.split("") }
    assert_raise(ArgumentError) { Fragment::Splitter.new(size: 0) }
  end

  def test_what_is_no_piece_is_passed_over
    joiner = Fragment::Joiner.new
    joiner.join("\0\0\2ab")
    ["", "\0\1\2", "\0\2\2x", "\0\3\2x", "\0\0\0x"].each { |bytes| assert_nil joiner.join(bytes) }
    assert_equal "abc", joiner.join("\0\1\2c")
  end
end
