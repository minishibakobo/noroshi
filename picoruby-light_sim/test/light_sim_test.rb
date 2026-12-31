class LightSimTest < Picotest::Test
  # Computed once; they show that nothing changed.
  GOLD = [[5860, 62_495], [26_182, 12_297], [24_992, 24_239], [197, 4286], [18_882, 64_911], [27_291, 17_532]].freeze
  SLOW = [42_300, 11_120].freeze
  STALLS = [8361, 14_701, 23_351].freeze

  def blinks(*times)
    out = "\0" * (times.size * 4)
    times.each_with_index { |time, i| 4.times { |j| out.setbyte(i * 4 + j, (time >> (8 * j)) & 255) } }
    out
  end

  # The first +count+ readings, one each millisecond.
  def readings(count, *times, **settings)
    clock = LightSim::Clock.new(step: 1000)
    sensor = LightSim::Sensor.new(blinks(*times), clock: clock, **settings)
    Array.new(count) do
      clock.uptime_us
      sensor.read_raw
    end
  end

  def test_the_clock_moves_when_looked_at
    clock = LightSim::Clock.new(step: 30)
    assert_equal [30, 60, 90], [clock.uptime_us, clock.uptime_us, clock.uptime_us]
    assert_equal 90, clock.time
  end

  def test_a_fast_clock
    clock = LightSim::Clock.new(step: 1_000_000, ppm: 500)
    9.times { clock.uptime_us }
    assert_equal 10_005_000, clock.uptime_us
    assert_equal 10_000_000, clock.time
  end

  def test_a_clock_that_stalls
    clock = LightSim::Clock.new(step: 100, stall: 5000, stall_every: 100_000)
    jumps = 0
    last = 0
    50_000.times do
      now = clock.uptime_us
      jumps += 1 if now - last == 5100
      last = now
    end
    assert_equal clock.time, 5_000_000 + jumps * 5000
    assert(jumps > 35 && jumps < 65)
  end

  def test_an_led_remembers_its_light
    clock = LightSim::Clock.new(step: 100)
    led = LightSim::LED.new(clock: clock)
    [0, 1, 1, 0, 1].each do |value|
      clock.uptime_us
      assert_equal 0, led.write(value)
    end
    clock.uptime_us
    assert(led.blinks == blinks(-200, 200, -100, 100))
    clock.uptime_us
    assert(led.blinks == blinks(-200, 200, -100, 100, 100))
  end

  def test_a_sensor_sees_the_blinks_and_then_darkness
    # a reading at the moment of a change has the light before it
    assert_equal [200, 200, 1200, 1200, 1200, 200, 200], readings(7, -2000, 3000)
    assert_equal [10, 40, 10], readings(3, -1000, 1000, dark: 10, light: 30)
  end

  def test_a_sensor_needs_time
    # 1 - 1 / e of the way after the time constant
    rising = readings(12, 20_000, dark: 0, light: 1000, rise: 1000)
    assert(rising[0] > 600 && rising[0] < 660)
    assert_equal 1000, rising[11]
    falling = readings(3, 1000, dark: 0, light: 1000, fall: 1000)
    assert(falling[1] > 340 && falling[1] < 400)
  end

  def test_a_lamp_that_flickers
    got = readings(20, dark: 0, flicker: 1000)
    assert_equal got[0, 10], got[10, 10]
    assert_equal 1000, got[4]
    assert_equal 0, got[9]
  end

  def test_a_lamp_that_is_lit
    assert_equal [200, 200, 700, 700], readings(4, lamp: 500, lamp_at: 3000)
  end

  def test_readings_stay_in_range
    assert_equal [0, 4095], readings(2, -1000, 1000, dark: -10, light: 9000)
    assert_equal 1023, readings(1, 1000, light: 9000, full: 1023)[0]
  end

  def test_noise_has_its_rms_and_comes_again_with_its_seed
    noise = readings(5000, dark: 2000, noise: 50, seed: 7)
    squares = 0
    noise.each { |v| squares += (v - 2000) * (v - 2000) }
    assert(squares / 5000 > 2250 && squares / 5000 < 2750)
    assert(noise == readings(5000, dark: 2000, noise: 50, seed: 7))
    assert(noise != readings(5000, dark: 2000, noise: 50, seed: 8))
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

  # All readings of +sensor+ as a String of 2 bytes each, one every +step+ microseconds.
  def recorded(count, step, times, **settings)
    clock = LightSim::Clock.new(step: step)
    sensor = LightSim::Sensor.new(blinks(*times), clock: clock, **settings)
    out = "\0" * (count * 2)
    count.times do |i|
      clock.uptime_us
      v = sensor.read_raw
      out.setbyte(i * 2, v & 255)
      out.setbyte(i * 2 + 1, v >> 8)
    end
    out
  end

  def test_a_seed_has_its_readings
    times = [-3001, 2003, -999, 5000, -20_000, 70_000, -70_001, 1, -1, 300]
    [{ noise: 100, seed: 7 }, { flicker: 900 }, { flicker: 900, flicker_hz: 120 }, { rise: 700, fall: 1900 },
     { lamp: 300, lamp_at: 37 * 50 }, { flicker: 900, flicker_hz: 101 }].each_with_index do |settings, i|
      assert_equal GOLD[i], adler32(recorded(4000, 37, times, **settings))
    end
    assert_equal SLOW, adler32(recorded(200, 1000, times, rise: 3000, fall: 1900, light: 4000))
  end

  def test_the_very_microsecond_of_a_change
    assert_equal [200, 200, 1200, 1200, 200, 1200, 200, 200], readings_each(1, 8, -2, 2, -1, 1)
    assert_equal [200, 1200, 200], readings_each(2, 3, -2, 0, 2, 0)
    assert_equal [1200, 200] * 5, readings_each(1, 10, *([1, -1] * 5))
    assert_equal [200, 200], readings_each(2, 2, 1, -1, 1, -1)
    # beyond 2**24 microseconds
    assert_equal [200, 1200, 200], readings_each(20_000_000, 3, -20_000_000, 20_000_000)
    assert_equal [1200, 200], readings_each(2_000_000_000, 2, 2_000_000_000, -2_000_000_000)
  end

  def readings_each(step, count, *times)
    clock = LightSim::Clock.new(step: step)
    sensor = LightSim::Sensor.new(blinks(*times), clock: clock)
    Array.new(count) do
      clock.uptime_us
      sensor.read_raw
    end
  end

  def test_the_times_of_an_led_have_four_bytes
    clock = LightSim::Clock.new(step: 20_000_001)
    led = LightSim::LED.new(clock: clock)
    led.write(1)
    clock.uptime_us
    led.write(0)
    clock.uptime_us
    assert(led.blinks == blinks(20_000_001, -20_000_001))
    assert(led.blinks == blinks(20_000_001, -20_000_001))
    led.write(1)
    clock.uptime_us
    assert(led.blinks == blinks(20_000_001, -20_000_001, 20_000_001))
  end

  def test_any_value_but_0_lights_the_led
    clock = LightSim::Clock.new(step: 1)
    led = LightSim::LED.new(clock: clock)
    led.write(1)
    clock.uptime_us
    led.write(2)
    clock.uptime_us
    assert(led.blinks == blinks(2))
  end

  def test_the_smallest_troubles
    assert_equal [200, 201], readings(20, flicker: 1).uniq.sort
    assert(readings(100, noise: 1).uniq.size > 1)
    clock = LightSim::Clock.new(step: 1, stall: 1, stall_every: 512)
    5000.times { clock.uptime_us }
    assert(clock.time > 5003)
  end

  def test_when_the_clock_stalls
    clock = LightSim::Clock.new(step: 1, stall: 1000, stall_every: 5120, seed: 7)
    at = []
    30_000.times do
      last = clock.time
      at << clock.uptime_us if clock.uptime_us - last > 1000
    end
    assert_equal STALLS, at[0, 3]
  end

  def test_what_happens_without_settings
    clock = LightSim::Clock.new
    50_000.times { clock.uptime_us }
    assert_equal 1_000_000, clock.time
    assert_equal 1_000_020, clock.uptime_us
    assert(recorded(100, 50, [], noise: 100) == recorded(100, 50, [], noise: 100, seed: 1))
    # the sensor follows at once, and a lamp is lit from the beginning
    assert_equal [1200, 200], readings_each(1, 2, 1)
    assert_equal [700], readings(1, lamp: 500)
    stalls = [LightSim::Clock.new(stall: 100), LightSim::Clock.new(stall: 100, stall_every: 100_000, seed: 1)]
    50_000.times { stalls.each { |stalling| stalling.uptime_us } }
    assert_equal stalls[0].time, stalls[1].time
  end

  def test_settings_that_cannot_work_raise
    [0, 1_000_000_001].each do |seed|
      assert_raise(ArgumentError) { LightSim::Clock.new(seed: seed) }
      assert_raise(ArgumentError) { LightSim::Sensor.new("", clock: LightSim::Clock.new, seed: seed) }
    end
    assert_raise(ArgumentError) { LightSim::Clock.new(step: 0) }
    LightSim::Clock.new(seed: 1_000_000_000, step: 1)
  end
end
