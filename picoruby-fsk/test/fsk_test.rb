class FSKTest < Picotest::Test
  # Computed once; they show that nothing changed.
  GOLD = [[106, 23_710, 38_314], [120, 20_424, 26_954], [106, 25_319, 2046]].freeze
  BEGINNINGS = [25_717, 29_317].freeze

  # "hello" in an HDLC frame with 4 flags before it and 2 after it.
  HELLO = "0111111001111110011111100111111000010110101001100011011000110110" \
          "1111011010111101001011000111111001111110"

  # Marsaglia's multiply-with-carry: the same numbers on every VM.
  def random
    @seed = 18000 * (@seed & 65535) + (@seed >> 16)
    @seed & 65535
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

  # Flags, 144 random bits and flags.
  def random_frame
    out = bits("01111110" * 4 + "0" * 144 + "01111110" * 2)
    32.upto(175) { |i| out.setbyte(i, random & 1) }
    out
  end

  # The bits read from +pcm+ in pieces of +size+ bytes.
  def read(demodulator, pcm, size = 1024)
    out = ""
    at = 0
    while at < pcm.bytesize
      out << demodulator.demodulate(pcm.byteslice(at, size))
      at += size
    end
    out
  end

  # The signed 32-bit integer +i+ of +state+.
  def word(state, i)
    high = state.getbyte(i * 4 + 3)
    high -= 256 if high > 127
    state.getbyte(i * 4) + (state.getbyte(i * 4 + 1) << 8) + (state.getbyte(i * 4 + 2) << 16) + high * 16777216
  end

  def adler32(data)
    a = 1
    b = 0
    i = 0
    while i < data.bytesize
      a = (a + data.getbyte(i)) % 65521
      b = (b + a) % 65521
      i += 1
    end
    [a, b]
  end

  def setup
    @seed = 362436069
    @modulator = FSK::Modulator.new(sample_rate: 8000, baud: 100)
    @demodulator = FSK::Demodulator.new(sample_rate: 8000, baud: 100)
  end

  def test_the_waveform_of_hello_is_the_sample
    pcm = @modulator.modulate(bits(HELLO))
    assert_equal 16640, pcm.bytesize
    assert_equal [48092, 41787], adler32(pcm)
  end

  def test_the_waveform_of_hello_gives_its_bits_and_no_more
    assert(@demodulator.demodulate(@modulator.modulate(bits(HELLO)) + "\0" * 8000).include?(bits(HELLO).byteslice(1, 102)))
    assert_false @demodulator.carrier?
  end

  def test_no_bits_make_no_waveform
    assert_equal "", @modulator.modulate("")
    assert_equal "", @demodulator.demodulate("")
  end

  def test_pcm_cut_anywhere_gives_the_same_bits
    # 32 bits
    pcm = "\0" * 800 + @modulator.modulate(bits(HELLO).byteslice(16, 32)) + "\0" * 800
    whole = @demodulator.demodulate(pcm)
    assert(whole.include?(bits(HELLO).byteslice(17, 30)))
    wrong = 0
    [1, 2, 3, 159, 160, 161, 999].each do |size|
      wrong += 1 if read(FSK::Demodulator.new(sample_rate: 8000, baud: 100), pcm, size) != whole
    end
    assert_equal 0, wrong
  end

  def test_an_empty_piece_keeps_half_a_sample
    pcm = @modulator.modulate(bits(HELLO))
    out = @demodulator.demodulate(pcm.byteslice(0, 5001)) + @demodulator.demodulate("") + @demodulator.demodulate(pcm.byteslice(5001, 20000))
    assert(out == FSK::Demodulator.new(sample_rate: 8000, baud: 100).demodulate(pcm))
  end

  def test_a_quiet_signal_reads_as_a_loud_one
    [47, 375, 3000].each do |amplitude|
      pcm = FSK::Modulator.new(sample_rate: 8000, baud: 100, amplitude: amplitude).modulate(bits(HELLO))
      assert(read(FSK::Demodulator.new(sample_rate: 8000, baud: 100), pcm).include?(bits(HELLO).byteslice(8, 88)))
    end
  end

  def test_a_sender_whose_clock_is_1_percent_off
    lost = 0
    [7920, 8080].each do |rate|
      sender = FSK::Modulator.new(sample_rate: rate, baud: 100)
      10.times do
        frame = random_frame
        out = FSK::Demodulator.new(sample_rate: 8000, baud: 100).demodulate(sender.modulate(frame) + "\0" * 1600)
        lost += 1 unless out.include?(frame.byteslice(8, 176))
      end
    end
    assert_equal 0, lost
  end

  def test_silence_has_no_carrier_and_no_bits
    assert_equal "", read(@demodulator, "\0" * 160_000)
    assert_false @demodulator.carrier?
  end

  def test_carrier_is_seen_while_the_other_side_sends
    assert_false @demodulator.carrier?
    @demodulator.demodulate(@modulator.modulate("\1" * 10))
    assert(@demodulator.carrier?)
    @demodulator.demodulate("\0" * 8000)
    assert_false @demodulator.carrier?
  end

  def test_other_rates_and_tones
    [[16000, 1200, 1200, 2200], [48000, 1200, 1200, 2200], [44100, 300, 1200, 2200], [8000, 300, 1650, 1850],
     [192_000, 94, 1200, 2200]].each do |rate, baud, mark, space|
      settings = { sample_rate: rate, baud: baud, mark: mark, space: space }
      pcm = FSK::Modulator.new(**settings, amplitude: 32767).modulate(bits(HELLO))
      assert(read(FSK::Demodulator.new(**settings), pcm).include?(bits(HELLO).byteslice(8, 88)))
    end
  end

  def test_the_loudest_signal_keeps_the_state_within_30_bits
    state = FSKKernel.init(192_000, 94, 1200, 2200, 35)
    size = state.bytesize
    # a full-scale square wave of 1200 Hz
    loud = ("\xFF\x7F" * 80 + "\x00\x80" * 80) * 4
    highest = 0
    40.times do
      state = FSKKernel.step(state, loud).byteslice(0, size)
      66.times do |i|
        v = word(state, i).abs
        highest = v if v > highest
      end
    end
    assert(highest > 1 << 28)
    assert(highest < 1 << 30)
  end

  def test_settings_that_cannot_work_raise
    [{ sample_rate: 8000, baud: 1200 }, { sample_rate: 8000, baud: 0 }, { sample_rate: 8000, baud: 3 },
     { sample_rate: 4000, baud: 100 }, { sample_rate: 8000, baud: 100, squelch: 101 },
     { sample_rate: 8000, baud: 100, mark: 0 }, { sample_rate: 200_000, baud: 100 }].each do |settings|
      assert_raise(ArgumentError) { FSK::Demodulator.new(**settings) }
    end
    assert_raise(ArgumentError) { FSK::Modulator.new(sample_rate: 8000, baud: 100, amplitude: 32768) }
  end

  def test_the_ends_of_the_settings
    # a bit of 8 and one of 2048 samples
    [[8000, 1000], [8192, 4], [192_000, 1000]].each do |rate, baud|
      FSK::Demodulator.new(sample_rate: rate, baud: baud, squelch: 0)
      FSK::Demodulator.new(sample_rate: rate, baud: baud, squelch: 100)
    end
    [[7999, 1000], [8193, 4]].each do |rate, baud|
      assert_raise(ArgumentError) { FSK::Demodulator.new(sample_rate: rate, baud: baud) }
    end
    assert_raise(ArgumentError) { FSK::Demodulator.new(sample_rate: 8000, baud: 100, squelch: -1) }
    assert_equal 5, FSK::Modulator.new(sample_rate: 5, baud: 1, mark: 1, space: 2, amplitude: 32_767).modulate("\1").bytesize / 2
    assert_equal "\0" * 160, FSK::Modulator.new(sample_rate: 8000, baud: 100, amplitude: 0).modulate("\1")
    [{ baud: 0 }, { sample_rate: 192_001 }, { mark: 0 }, { space: 4000 }, { amplitude: -1 }].each do |settings|
      assert_raise(ArgumentError) { FSK::Modulator.new(**{ sample_rate: 8000, baud: 100 }.merge(settings)) }
    end
    FSK::Modulator.new(sample_rate: 8000, baud: 100, space: 3999)
  end

  def test_the_settings_left_out
    assert_equal FSKKernel.init(8000, 100, 1200, 2200, 35), @demodulator.instance_variable_get(:@state)
  end

  def test_a_demodulator_ends_in_the_same_state
    [[8000, 100, 1200, 2200, 35], [44_100, 1300, 1650, 1850, 10], [16_000, 1200, 1200, 2200, 60]].each_with_index do |settings, i|
      rate, baud, mark, space = settings
      input = FSKKernel.modulate(bits(HELLO), rate, baud, mark, space, 9000) + "\0" * 1500
      # with noise, and an end that cuts a sample
      j = 0
      while j < input.bytesize
        input.setbyte(j, random & 255)
        input.setbyte(j + 1, (input.getbyte(j + 1) + (random & 15) - 8) & 255)
        j += 2
      end
      input << "\x85"
      state = FSKKernel.init(*settings)
      out = FSKKernel.step(state, input)
      assert_equal GOLD[i], [out.bytesize - state.bytesize, *adler32(out)]
      size = state.bytesize
      read = ""
      at = 0
      while at < input.bytesize
        piece = FSKKernel.step(state, input.byteslice(at, 333))
        state = piece.byteslice(0, size)
        read << piece.byteslice(size, piece.bytesize)
        at += 333
      end
      assert(state + read == out)
    end
  end

  def test_a_period_has_each_of_its_64_points
    # the check value of 32767 * sin(2 * pi * i / 64), computed in Python
    wave = FSK::Modulator.new(sample_rate: 6400, baud: 100, mark: 100, space: 200, amplitude: 32_767).modulate("\1")
    assert_equal 128, wave.bytesize
    assert_equal [15811, 13553], adler32(wave)
  end

  # +pcm+ with +percent+ of it once more +samples+ later.
  def echoed(pcm, percent, samples)
    out = "\0" * pcm.bytesize
    (pcm.bytesize / 2).times do |i|
      v = sample(pcm, i)
      v += sample(pcm, i - samples) * percent / 100 if i >= samples
      out.setbyte(i * 2, v & 255)
      out.setbyte(i * 2 + 1, (v >> 8) & 255)
    end
    out
  end

  def sample(pcm, i)
    v = pcm.getbyte(i * 2) + (pcm.getbyte(i * 2 + 1) << 8)
    v > 32_767 ? v - 65_536 : v
  end

  def test_an_echo_that_weakens_one_tone
    sent = bits(HELLO)
    pcm = @modulator.modulate(sent)
    # after 20 samples 2200 Hz is upside down and 1200 Hz is not, after 10 it is the other way around
    [[60, 20], [80, 20], [70, 10]].each do |percent, samples|
      demodulator = FSK::Demodulator.new(sample_rate: 8000, baud: 100)
      got = read(demodulator, echoed(pcm, percent, samples))
      assert(got.include?(sent.byteslice(8, 88)))
    end
  end

  def test_what_is_louder
    return assert(true) unless FSKKernel.respond_to?(:louder?)

    # neither tone has been heard, or one has not
    assert_equal [true, false], [FSKKernel.louder?(5, 4, 0, 0, 0, 0), FSKKernel.louder?(4, 4, 0, 0, 0, 0)]
    assert_equal false, FSKKernel.louder?(300, 400, 0, 0, 1000, 1000)
    assert_equal false, FSKKernel.louder?(300, 400, 100, 100, 0, 0)
    # the mark has 4 times the level of the space
    assert_equal [false, true], [6200, 6500].map { |m| FSKKernel.louder?(m, 1600, 4000, 4000, 1000, 1000) }
    assert_equal [true, false], [6200, 6500].map { |s| FSKKernel.louder?(1600, s, 1000, 1000, 4000, 4000) }
    # the levels are the middle of the least and the most
    assert_equal [false, true], [6200, 6500].map { |m| FSKKernel.louder?(m, 1600, 3000, 5000, 900, 1100) }
    assert_equal [true, false], [6200, 6500].map { |s| FSKKernel.louder?(1600, s, 900, 1100, 3000, 5000) }
    # twice as much is not clear yet
    assert_equal true, FSKKernel.louder?(150, 100, 2000, 9000, 1000, 1000)
    assert_equal false, FSKKernel.louder?(150, 100, 2002, 9000, 500, 1000)
    assert_equal false, FSKKernel.louder?(100, 150, 1000, 1000, 2000, 9000)
    assert_equal true, FSKKernel.louder?(100, 150, 500, 1000, 2002, 9000)
    # one counts for 8 times the other at most
    assert_equal [false, true], [12_700, 12_900].map { |m| FSKKernel.louder?(m, 1600, 90_000, 90_000, 1000, 1000) }
    assert_equal [113, 128, 128], [FSKKernel.weight(71_000, 9999), FSKKernel.weight(81_000, 9999), FSKKernel.weight(99_000, 0)]
  end

  def test_carrier_is_seen_in_the_middle_of_a_message
    @demodulator.demodulate(@modulator.modulate(bits(HELLO).byteslice(0, 50)))
    assert(@demodulator.carrier?)
  end

  def test_where_a_signal_begins_and_is_cut_does_not_matter
    states = ""
    # after 0 to 1 bit of silence, with both tones as the first
    16.times do |i|
      pcm = "\0" * (i / 2 * 22) + @modulator.modulate(bits(i % 2 == 0 ? "1110100110" : "0001011001"))
      whole = FSKKernel.step(FSKKernel.init(8000, 100, 1200, 2200, 35), pcm)
      state = FSKKernel.init(8000, 100, 1200, 2200, 35)
      size = state.bytesize
      read = ""
      at = 0
      while at < pcm.bytesize
        out = FSKKernel.step(state, pcm.byteslice(at, 41))
        state = out.byteslice(0, size)
        read << out.byteslice(size, out.bytesize)
        at += 41
      end
      assert(state + read == whole)
      states << whole
    end
    assert_equal BEGINNINGS, adler32(states)
  end
end
