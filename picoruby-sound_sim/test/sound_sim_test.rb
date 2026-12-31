class SoundSimTest < Picotest::Test
  # Computed once; they show that nothing changed.
  GOLD = [[6000, 44_880, 56_945], [6000, 5631, 45_260], [5994, 39_718, 25_742], [6668, 63_844, 58_198], [5456, 41_241, 27_811],
          [6000, 32_393, 14_900], [6000, 58_825, 62_670], [6000, 1172, 4259]].freeze

  def pcm(*samples)
    out = "\0" * (samples.size * 2)
    samples.each_with_index do |v, i|
      out.setbyte(i * 2, v & 255)
      out.setbyte(i * 2 + 1, (v >> 8) & 255)
    end
    out
  end

  def samples(pcm)
    Array.new(pcm.bytesize / 2) do |i|
      v = pcm.getbyte(i * 2) + (pcm.getbyte(i * 2 + 1) << 8)
      v > 32_767 ? v - 65_536 : v
    end
  end

  # What arrives of +values+ at 1000 samples a second.
  def pass(values, **settings)
    samples(SoundSim::Path.new(sample_rate: 1000, **settings).pass(pcm(*values)))
  end

  def test_a_path_without_settings_changes_nothing
    values = [0, 1, -1, 32_767, -32_768 + 1, 12_345]
    assert_equal values, pass(values)
    assert_equal [], pass([])
  end

  def test_gain_and_clip
    assert_equal [50, -50, 500], pass([100, -100, 1000], gain: 50)
    assert_equal [200, 1500, -1500], pass([100, 1000, -1000], gain: 200, clip: 1500)
  end

  def test_echo
    assert_equal [1000, 0, 500, 0, 0], pass([1000, 0, 0, 0, 0], echo: 50, echo_us: 2000)
  end

  def test_the_sum_stays_a_sample
    assert_equal [30_000, 32_767, 32_767], pass([30_000, 30_000, 30_000], echo: 100, echo_us: 1000)
    assert_equal [-30_000, -32_768], pass([-30_000, -30_000], echo: 100, echo_us: 1000)
  end

  def test_the_clock
    ramp = Array.new(1000) { |i| i * 10 }
    fast = pass(ramp, ppm: 10_000)
    assert_equal 991, fast.size
    assert_equal 5050, fast[500]
    slow = pass(ramp, ppm: -10_000)
    assert_equal 1011, slow.size
    assert_equal 4950, slow[500]
  end

  def test_a_lowpass_keeps_a_low_tone_and_weakens_a_high_one
    low = pass(Array.new(200, 10_000), lowpass: 50)
    assert(low[-1] > 9900)
    high = pass(Array.new(200) { |i| i % 2 == 0 ? 10_000 : -10_000 }, lowpass: 50)
    assert(high[-1].abs < 2000)
  end

  def test_noise_has_its_rms_and_comes_again_with_its_seed
    noise = pass([0] * 20_000, noise: 1000, seed: 5)
    sum = 0
    squares = 0
    noise.each do |v|
      sum += v
      squares += v * v / 1000
    end
    # the table of 4096 numbers has a mean and an RMS of its own
    assert((sum / 20_000).abs < 50)
    assert(squares / 20 > 900_000 && squares / 20 < 1_100_000)
    assert(noise == pass([0] * 20_000, noise: 1000, seed: 5))
    assert(noise != pass([0] * 20_000, noise: 1000, seed: 6))
  end

  def test_gaps
    values = pass([1000] * 30_000, gap_ms: 20, gap_every_ms: 500)
    runs = []
    before = 1000
    values.each do |v|
      runs << 0 if v == 0 && before != 0
      runs[-1] += 1 if v == 0
      before = v
    end
    assert(runs.size > 40 && runs.size < 80)
    runs.each { |run| assert(run >= 20 && run <= 42) }
  end

  def test_settings_that_cannot_work_raise
    [{ seed: 0 }, { ppm: 100_001 }, { gap_every_ms: 0 }].each do |settings|
      assert_raise(ArgumentError) { SoundSim::Path.new(sample_rate: 8000, **settings) }
    end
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

  WAVE = Array.new(3000) { |i| (i * 7919 % 20_011) - 10_005 }

  def test_a_seed_has_its_sound
    [{ noise: 3000, seed: 7 }, { gap_ms: 7, gap_every_ms: 90, seed: 7 }, { ppm: 1234 }, { ppm: -100_000 }, { ppm: 100_000 },
     { lowpass: 100 }, { lowpass: 400 }, { lowpass: 1300 }].each_with_index do |settings, i|
      out = SoundSim::Path.new(sample_rate: 3000, **settings).pass(pcm(*WAVE))
      assert_equal GOLD[i], [out.bytesize, *adler32(out)]
    end
  end

  def test_between_two_samples
    # a sample every 1.01 of the ramp, and one every 0.99
    ramp = Array.new(200) { |i| i * 100 }
    assert_equal [0, 101, 202, 5050], pass(ramp, ppm: 10_000).values_at(0, 1, 2, 50)
    assert_equal [0, 99, 198, 4950], pass(ramp, ppm: -10_000).values_at(0, 1, 2, 50)
  end

  def test_the_lowpass_takes_its_time
    # from 0 to 10000, 1 - e**-(2 pi 50 / 1000) of what is left with each sample
    got = pass([10_000] * 5, lowpass: 50)
    [2696, 4665, 6103, 7154, 7921].each_with_index { |v, i| assert((got[i] - v).abs < 20) }
  end

  def test_the_ends_of_the_settings
    [{ seed: 1_000_000_000 }, { ppm: 100_000 }, { gap_every_ms: 1 }, { gap_every_ms: 30_000 }].each do |settings|
      assert_equal [100], pass([100], **settings)
    end
    [{ seed: 1_000_000_001 }, { ppm: -100_001 }, { gap_every_ms: 30_001 }].each do |settings|
      assert_raise(ArgumentError) { SoundSim::Path.new(sample_rate: 8000, **settings) }
    end
  end

  def test_what_happens_without_settings
    # an echo of 50 ms and gaps about every second
    out = pass([100] + [0] * 60, echo: 100)
    assert_equal 100, out[50]
    assert_equal pass(WAVE, noise: 500, gap_ms: 5), pass(WAVE, noise: 500, gap_ms: 5, seed: 1, gap_every_ms: 1000)
    assert_equal WAVE, pass(WAVE)
  end

  def test_the_smallest_troubles
    assert(pass([0] * 100, noise: 1).uniq.size > 1)
    assert(pass([1] * 3000, gap_ms: 1, gap_every_ms: 100).include?(0))
  end

  def test_the_largest_samples
    assert_equal [16_384, 32_767], pass([16_384, 16_384], echo: 100, echo_us: 1000)
    assert_equal [32_767, -32_767], pass([32_767, -32_768])
    assert_equal [32_766, 32_767, 32_767], pass([16_383, 16_383, 16_383], gain: 200, echo: 1, echo_us: 1000)
    assert_equal [-32_768], pass([-16_384, -16_384], gain: 200, echo: 1, echo_us: 1000)[1, 1]
  end
end
