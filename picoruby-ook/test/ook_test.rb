class OOKTest < Picotest::Test
  # "hello" in an HDLC frame with a flag before it and one after it.
  HELLO = "011111100001011010100110001101100011011011110110101111010010110001111110"

  # Marsaglia's multiply-with-carry: the same numbers on every VM.
  def random(n)
    @seed = 18000 * (@seed & 65535) + (@seed >> 16)
    (@seed & 65535) % n
  end

  def bits(text)
    out = "\0" * text.bytesize
    i = 0
    while i < out.bytesize
      out.setbyte(i, 1) if text.getbyte(i) == 49
      i += 1
    end
    out
  end

  def random_bits(size)
    out = "\0" * size
    size.times { |i| out.setbyte(i, random(2)) }
    out
  end

  # +times+ as a String of blinks.
  def blinks(*times)
    out = "\0" * (times.size * 4)
    times.each_with_index { |time, i| 4.times { |j| out.setbyte(i * 4 + j, (time >> (8 * j)) & 255) } }
    out
  end

  # The times in +blinks+.
  def times(blinks)
    Array.new(blinks.bytesize / 4) do |i|
      high = blinks.getbyte(i * 4 + 3)
      high -= 256 if high > 127
      blinks.getbyte(i * 4) + (blinks.getbyte(i * 4 + 1) << 8) + (blinks.getbyte(i * 4 + 2) << 16) + high * 16777216
    end
  end

  def setup
    @seed = 362436069
    @modulator = OOK::Modulator.new(baud: 100)
    @demodulator = OOK::Demodulator.new(baud: 100)
  end

  def test_the_light_of_hello_is_the_sample
    sample = [-10, 60, -40, 10, -10, 20, -10, 10, -10, 10, -20, 20, -30, 20, -10, 20, -30, 20, -10, 20, -10, 40, -10,
              20, -10, 10, -10, 40, -10, 10, -20, 10, -10, 20, -30, 60, -10].map { |ms| ms * 1000 }
    assert_equal sample, times(@modulator.modulate(bits(HELLO)))
    assert(@demodulator.demodulate(blinks(*sample)) == bits(HELLO))
  end

  def test_no_bits_make_no_light
    assert_equal "", @modulator.modulate("")
    assert_equal "", @demodulator.demodulate("")
  end

  def test_a_bit_of_no_whole_microseconds_does_not_drift
    [[300, 3_333], [1200, 833]].each do |baud, bit|
      light = times(OOK::Modulator.new(baud: baud).modulate("\0\1" * baud))
      total = 0
      light.each { |time| total += time.abs }
      assert_equal 2_000_000, total
      light.each { |time| assert(time.abs == bit || time.abs == bit + 1) }
    end
  end

  def test_random_bits_at_every_speed_come_back
    [1, 100, 300, 1200, 9600, 99_999, 100_000].each do |baud|
      sent = random_bits(500)
      assert(OOK::Demodulator.new(baud: baud).demodulate(OOK::Modulator.new(baud: baud).modulate(sent)) == sent)
    end
  end

  def test_blinks_cut_anywhere_give_the_same_bits
    sent = random_bits(300)
    light = @modulator.modulate(sent)
    [1, 2, 3, 4, 5, 7, 333].each do |size|
      demodulator = OOK::Demodulator.new(baud: 100)
      got = ""
      at = 0
      while at < light.bytesize
        got << demodulator.demodulate(light.byteslice(at, size)) << demodulator.demodulate("")
        at += size
      end
      assert(got == sent)
    end
  end

  def test_times_of_one_level_in_a_row_are_one_time
    assert_equal "\1\1\1\0\0", @demodulator.demodulate(blinks(1000, 9000, 4000, 16_000, -3000, -17_000))
    assert_equal "\1", @demodulator.demodulate(blinks(10_000))
    assert_equal "\1", @demodulator.demodulate(blinks(10_000))
  end

  def test_a_bit_comes_when_half_of_it_has_passed
    assert_equal "", @demodulator.demodulate(blinks(4999))
    assert_equal "\1", @demodulator.demodulate(blinks(1))
    assert_equal "", @demodulator.demodulate(blinks(9999))
    assert_equal "\1", @demodulator.demodulate(blinks(1))
  end

  def test_light_that_looks_longer_or_shorter_than_it_was
    sent = random_bits(400)
    [4900, -4900].each do |more|
      light = blinks(*times(@modulator.modulate(sent)).map { |time| time + more })
      assert(OOK::Demodulator.new(baud: 100).demodulate(light) == sent)
    end
  end

  def test_changes_shorter_than_half_a_bit_are_none
    # 3 on, 2 off, 1 on
    light = blinks(12_000, -4000, 14_000, -9000, 2000, -9000, 10_000)
    assert_equal "\1\1\1\0\0\1", @demodulator.demodulate(light)
  end

  def test_a_sender_whose_clock_is_5_percent_off
    [95, 105].each do |baud|
      # runs of up to 8 equal bits
      sent = bits(HELLO + "0111111100000000" + HELLO)
      assert(OOK::Demodulator.new(baud: 100).demodulate(OOK::Modulator.new(baud: baud).modulate(sent)) == sent)
    end
  end

  def test_a_level_that_stays_gives_max_run_bits
    demodulator = OOK::Demodulator.new(baud: 100, max_run: 5)
    assert_equal "\0" * 5, demodulator.demodulate(blinks(-1_000_000_000, -1_000_000_000, -1_000_000_000))
    assert_equal "\1" * 5, demodulator.demodulate(blinks(50_000))
    assert_equal "", demodulator.demodulate(blinks(1_000_000_000))
    assert_equal "\0\1", demodulator.demodulate(blinks(-10_000, 10_000))
    assert_equal 2100, @demodulator.demodulate(blinks(-1_000_000_000)).bytesize
  end

  def test_a_time_beyond_the_longest_counts_as_the_longest
    demodulator = OOK::Demodulator.new(baud: 1, max_run: 5000)
    assert_equal 1000, demodulator.demodulate("\xFF\xFF\xFF\x7F").bytesize
    assert_equal 1000, demodulator.demodulate("\x00\x00\x00\x80").bytesize
  end

  def test_a_run_beyond_the_longest_time_is_sent_in_parts
    light = OOK::Modulator.new(baud: 1).modulate("\1" * 2500)
    assert_equal [1_000_000_000, 1_000_000_000, 500_000_000], times(light)
    assert(OOK::Demodulator.new(baud: 1, max_run: 3000).demodulate(light) == "\1" * 2500)
  end

  def test_settings_that_cannot_work_raise
    [0, 100_001].each do |baud|
      assert_raise(ArgumentError) { OOK::Modulator.new(baud: baud) }
      assert_raise(ArgumentError) { OOK::Demodulator.new(baud: baud) }
    end
    assert_raise(ArgumentError) { OOK::Demodulator.new(baud: 100, max_run: 0) }
  end

  def test_the_very_microsecond_of_each_bit
    # speeds whose bits have no whole microseconds
    [3, 101, 300, 700, 99_999].each do |baud|
      [1, -1].each do |sign|
        demodulator = OOK::Demodulator.new(baud: baud)
        # a change begins the run, but for the darkness at the start
        time = 0
        wrong = 0
        20.times do |i|
          at = 500_000 / baud + i * 1_000_000 / baud
          wrong += 1 if demodulator.demodulate(blinks((at - 1 - time) * sign)) != "" && at - 1 > time
          wrong += 1 if demodulator.demodulate(blinks(sign)) != (sign > 0 ? "\1" : "\0")
          time = at
        end
        assert_equal 0, wrong
      end
    end
  end

  def test_the_microseconds_of_blinks_cut_anywhere
    # the shortest times that are bits, and one less at the end
    light = blinks(5000, -5000, 5000, -5000, 5000, -5000, 5000, -4999)
    [1, 2, 3, 5].each do |size|
      demodulator = OOK::Demodulator.new(baud: 100)
      got = ""
      at = 0
      while at < light.bytesize
        got << demodulator.demodulate(light.byteslice(at, size))
        at += size
      end
      assert_equal "\1\0\1\0\1\0\1", got
    end
  end

  def test_a_short_change_is_forgotten
    # twice 3 ms of darkness, with light between them
    assert_equal "\1\1", @demodulator.demodulate(blinks(5000, -3000, 1000, -3000, 5999))
    assert_equal "", @demodulator.demodulate(blinks(7000))
    assert_equal "\1", @demodulator.demodulate(blinks(1))
  end

  def test_the_time_0_is_nothing
    assert_equal "\1", @demodulator.demodulate(blinks(3000, 0, 2000))
  end

  def test_the_smallest_max_run
    assert_equal "\1\0", OOK::Demodulator.new(baud: 100, max_run: 1).demodulate(blinks(50_000, -50_000))
  end

  def test_long_times_to_the_microsecond
    read = lambda { |bytes| OOK::Demodulator.new(baud: 1, max_run: 5000).demodulate(bytes) }
    [[995_000_000, 995], [999_499_999, 999], [999_500_000, 1000]].each do |time, bits|
      assert(read.(blinks(time)) == "\1" * bits)
      assert(read.(blinks(-time)) == "\0" * bits)
    end
    # beyond the longest: 1007 seconds, and the ends of 32 bits
    [["\xC0\x99\x05\x3C", "\1"], ["\xFF\xFF\xFF\x7F", "\1"], ["\x40\x66\xFA\xC3", "\0"], ["\x00\x00\x00\x80", "\0"]].each do |bytes, bit|
      assert(read.(bytes) == bit * 1000)
      assert(read.(bytes + blinks(bit == "\1" ? 499_999 : -499_999)) == bit * 1000)
      assert(read.(bytes + blinks(bit == "\1" ? 500_000 : -500_000)) == bit * 1001)
    end
  end
end
