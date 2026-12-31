class FMSimTest < Picotest::Test
  # Computed once; they show that nothing changed.
  GOLD = [[42_847, 53_997], [39_661, 42_973], [47_429, 35_860], [44_891, 55_949], [34_125, 2890], [20_270, 37_886]].freeze

  def adler32(data)
    a = 1
    b = 0
    data.each_byte do |byte|
      a = (a + byte) % 65_521
      b = (b + a) % 65_521
    end
    [a, b]
  end

  # 0.05 s of a tone of +hz+ at 24000 samples a second, with an amplitude of 12000.
  def tone(hz)
    out = "\0" * 2400
    1200.times do |i|
      v = FMSim::Angle.sine(i * hz * 8 / 24_000 * 8192 + i * hz * 8 % 24_000 * 8192 / 24_000) * 12_000 / 16_384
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

  # The mean of the squares of +samples+, in 1000.
  def power(samples)
    sum = 0
    samples.each { |v| sum += v * v / 1000 }
    sum / samples.size
  end

  # The power of a tone that has passed, once the filters are settled.
  def passed(hz, **settings)
    out = samples(FMSim::Path.new(sample_rate: 24_000, around_ms: 0, cn: 60, **settings).pass(tone(hz)))
    power(out[400, 800])
  end

  def test_angles
    assert_equal [0, 16_384, 0, -16_384], [0, 16_384, 32_768, 49_152].map { |angle| FMSim::Angle.sine(angle) }
    assert_equal [0, 16_384, 32_768, -16_384], [[5, 0], [0, 5], [-5, 0], [0, -5]].map { |x, y| FMSim::Angle.of(x, y) }
    assert_equal 0, FMSim::Angle.of(0, 0)
    worst = 0
    # each angle back from its sine and cosine
    0.step(65_535, 97) do |angle|
      back = FMSim::Angle.of(FMSim::Angle.sine(angle + 16_384), FMSim::Angle.sine(angle))
      wrong = ((back - angle + 32_768) & 65_535) - 32_768
      wrong = -wrong if wrong < 0
      worst = wrong if wrong > worst
    end
    assert(worst < 50)
  end

  def test_both_tones_pass_about_alike
    # within 2 dB
    low = passed(1200)
    high = passed(2200)
    assert(low * 100 / high < 160 && high * 100 / low < 160)
    # of the 72000 of a sine of 12000
    assert(high > 28_000 && high < 45_000)
  end

  def test_an_emphasis_on_one_side_weakens_a_tone
    assert(passed(2200, de_emphasis: false) > passed(1200, de_emphasis: false) * 2)
    assert(passed(1200, pre_emphasis: false) > passed(2200, pre_emphasis: false) * 4)
    flat = passed(1200, pre_emphasis: false, de_emphasis: false)
    assert(flat * 100 / passed(1200) > 90 && flat * 100 / passed(1200) < 110)
  end

  def test_low_and_high_tones_are_weakened
    flat = { pre_emphasis: false, de_emphasis: false }
    assert(passed(100, **flat) * 4 < passed(1200, **flat))
    assert(passed(5000, **flat) * 2 < passed(1200, **flat))
  end

  def test_an_offset_is_not_heard
    assert((passed(1200, offset: 1000) - passed(1200)).abs * 20 < passed(1200))
  end

  def test_a_deviation_beyond_the_limit_is_cut_off
    # received louder by the same factor as it was sent weaker
    flat = { pre_emphasis: false, de_emphasis: false }
    assert((passed(1200, deviation: 1500, **flat) - passed(1200, **flat)).abs * 10 < passed(1200, **flat))
    assert(passed(1200, limit: 1000, **flat) * 4 < passed(1200, **flat))
  end

  def test_no_carrier_is_loud_noise
    path = FMSim::Path.new(sample_rate: 24_000, around_ms: 50, cut_ms: 20)
    out = samples(path.pass("\0" * 4800))
    assert_equal 1200 + 2400 + 1200, out.size
    # before, in the part that is cut, with the carrier and after
    assert(power(out[100, 1000]) > 3000)
    assert(power(out[1200, 450]) > 3000)
    assert(power(out[2200, 1300]) < 200)
    assert(power(out[3700, 1000]) > 3000)
  end

  def test_a_weaker_carrier_has_more_noise
    noise = [40, 20, 10, 5].map { |cn| power(samples(FMSim::Path.new(sample_rate: 24_000, around_ms: 0, cn: cn).pass("\0" * 9600))[400, 4000]) }
    assert(noise[1] > noise[0] * 10)
    assert(noise[2] > noise[1] * 5)
    assert(noise[3] > noise[2] * 2)
  end

  def test_a_seed_has_its_sound
    [{ seed: 7 }, { cn: 8 }, { offset: -700, cn: 25 }, { pre_emphasis: false, deviation: 2500 }, { de_emphasis: false, cut_ms: 9 },
     { limit: 2000, around_ms: 3 }].each_with_index do |settings, i|
      assert_equal GOLD[i], adler32(FMSim::Path.new(sample_rate: 24_000, **{ around_ms: 5 }.merge(settings)).pass(tone(1700)))
    end
  end

  def test_settings_that_cannot_work_raise
    [{ sample_rate: 19_999 }, { sample_rate: 48_001 }, { cn: -1 }, { cn: 61 }, { seed: 0 }, { seed: 1_000_000_001 }].each do |settings|
      assert_raise(ArgumentError) { FMSim::Path.new(**{ sample_rate: 24_000 }.merge(settings)) }
    end
    [{ sample_rate: 20_000 }, { sample_rate: 48_000 }, { cn: 0 }, { cn: 60 }, { seed: 1_000_000_000 }].each do |settings|
      FMSim::Path.new(**{ sample_rate: 24_000 }.merge(settings))
    end
  end

  def test_the_noise_around_by_default
    assert_equal 4800 * 2, FMSim::Path.new(sample_rate: 24_000).pass("").bytesize
  end
end
