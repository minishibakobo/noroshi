class BitSimTest < Picotest::Test
  # Computed once; they show that nothing changed.
  GOLD = [20_041, 10_581, 64_929].freeze

  BITS = "\0\1\1\0\1" * 4000

  def test_a_path_without_errors_changes_nothing
    path = BitSim::Path.new
    assert(path.pass(BITS) == BITS)
    assert_equal "", path.pass("")
    assert_equal [0, 0, 0], [path.flipped, path.dropped, path.added]
  end

  def test_all_bits_wrong_missing_or_doubled
    assert_equal "\1\0\0", BitSim::Path.new(flip: 10_000).pass("\0\1\1")
    assert_equal "", BitSim::Path.new(drop: 10_000).pass("\0\1\1")
    path = BitSim::Path.new(extra: 10_000)
    out = path.pass("\0\1\1" * 100)
    assert_equal 600, out.bytesize
    300.times { |i| assert_equal "\0\1\1".getbyte(i % 3), out.getbyte(i * 2 + 1) }
    ones = 0
    300.times { |i| ones += out.getbyte(i * 2) }
    assert(ones > 110 && ones < 190)
    assert_equal 300, path.added
  end

  def test_the_rate_of_wrong_bits
    path = BitSim::Path.new(flip: 100)
    out = path.pass(BITS)
    wrong = 0
    BITS.bytesize.times { |i| wrong += 1 if out.getbyte(i) != BITS.getbyte(i) }
    assert_equal wrong, path.flipped
    # 200 are expected, with a standard deviation of 14
    assert(wrong > 130 && wrong < 270)
  end

  def test_the_rates_of_missing_and_extra_bits
    path = BitSim::Path.new(drop: 100, extra: 200)
    size = path.pass(BITS).bytesize
    assert_equal BITS.bytesize - path.dropped + path.added, size
    assert(path.dropped > 130 && path.dropped < 270)
    assert(path.added > 300 && path.added < 500)
    assert_equal 0, path.flipped
  end

  def test_bits_cut_anywhere_have_the_same_errors
    whole = BitSim::Path.new(flip: 300, drop: 300, extra: 300).pass(BITS)
    path = BitSim::Path.new(flip: 300, drop: 300, extra: 300)
    pieces = ""
    at = 0
    while at < BITS.bytesize
      pieces << path.pass(BITS.byteslice(at, 77))
      at += 77
    end
    assert(pieces == whole)
  end

  def test_another_seed_has_other_errors
    assert(BitSim::Path.new(flip: 300, seed: 2).pass(BITS) != BitSim::Path.new(flip: 300).pass(BITS))
  end

  def test_settings_that_cannot_work_raise
    [{ flip: -1 }, { flip: 10_001 }, { drop: -1 }, { drop: 10_001 }, { extra: -1 }, { extra: 10_001 }, { seed: 0 },
     { seed: 1_000_000_001 }].each do |settings|
      assert_raise(ArgumentError) { BitSim::Path.new(**settings) }
    end
    BitSim::Path.new(seed: 1_000_000_000)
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

  def test_a_seed_has_its_errors
    out = BitSim::Path.new(flip: 3000, drop: 1500, extra: 1500, seed: 7).pass(BITS)
    assert_equal GOLD, [out.bytesize, *adler32(out)]
  end
end
