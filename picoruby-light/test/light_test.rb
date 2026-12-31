class LightTest < Picotest::Test
  # A clock that moves +step+ microseconds with each look, and 0 when told to stand.
  class Clock
    attr_accessor :now

    def initialize(step = 10)
      @step = step
      @now = 1000
    end

    def uptime_us
      @now += @step
    end
  end

  # Notes the time of each write.
  class LED
    attr_reader :writes

    def initialize(clock)
      @clock = clock
      @writes = []
    end

    def write(value)
      @writes << [@clock.now, value]
      0
    end
  end

  # Gives +values+ in order and then the last one.
  class Values
    def initialize(*values)
      @values = values
    end

    def read_raw
      @values.size > 1 ? @values.shift : @values[0]
    end
  end

  def blinks(*times)
    out = "\0" * (times.size * 4)
    times.each_with_index { |time, i| 4.times { |j| out.setbyte(i * 4 + j, (time >> (8 * j)) & 255) } }
    out
  end

  # The times in +blinks+, with those of one level in a row added.
  def times(blinks)
    out = []
    (blinks.bytesize / 4).times do |i|
      time = LightKernel.time_at(blinks, i)
      if out.size > 0 && (out[-1] > 0) == (time > 0)
        out[-1] += time
      else
        out << time
      end
    end
    out
  end

  # What a reader with a reading each millisecond sees in +values+.
  def seen(*values, **settings)
    times(Light::Reader.new(Values.new(*values), clock: Clock.new, interval: 1000, **settings).read(values.size))
  end

  def test_the_led_is_lit_for_the_times
    clock = Clock.new
    led = LED.new(clock)
    assert_nil Light::Writer.new(led, clock: clock).write(blinks(-500, 2000, -1000, 300))
    assert_equal [[1010, 0], [1510, 1], [3510, 0], [4510, 1], [4810, 0]], led.writes
  end

  def test_delays_do_not_add_up
    clock = Clock.new(70)
    led = LED.new(clock)
    Light::Writer.new(led, clock: clock).write(blinks(*([1000, -1000] * 50)))
    assert_equal 101, led.writes.size
    late = led.writes[-1][0] - 1070 - 100_000
    assert(late >= 0 && late < 70)
  end

  def test_no_blinks_leave_the_led_off
    clock = Clock.new
    led = LED.new(clock)
    Light::Writer.new(led, clock: clock).write("")
    assert_equal [[1010, 0]], led.writes
  end

  def test_readings_become_times
    assert_equal [-2000, 3000, -1000], seen(100, 100, 900, 900, 900, 100, 100)
  end

  def test_the_line_between_on_and_off_follows_the_light
    assert_equal [-2000, 2000, -1000], seen(10, 10, 210, 210, 10, 10)
    assert_equal [-2000, 2000, -1000], seen(3000, 3000, 3200, 3200, 3000, 3000)
    assert_equal [-2000, 2000, -1000], seen(0, 0, 65_535, 65_535, 0, 0)
  end

  def test_a_difference_below_the_contrast_is_darkness
    assert_equal [-5000], seen(100, 199, 100, 199, 100, 199)
    assert_equal [-1000, 1000, -1000, 1000, -1000], seen(100, 200, 100, 200, 100, 200)
    assert_equal [-1000, 1000, -1000], seen(100, 110, 100, 100, contrast: 10)
  end

  def test_near_the_line_the_level_stays
    # the line is at 500, and 550 and 450 are too near it
    assert_equal [-1000, 4000, -3000], seen(0, 1000, 550, 450, 550, 0, 450, 550, 0)
  end

  def test_a_lamp_lit_for_long_becomes_darkness
    got = seen(100, *Array.new(5000, 900), *Array.new(5000, 100), *Array.new(10, 900), 100)
    assert_equal 4, got.size
    # the memory times the logarithm of 800 / 100
    assert(got[1] > 2_000_000 && got[1] < 2_200_000)
    assert_equal 10_000, got[3]
  end

  def test_reads_in_pieces_are_one_light
    values = Array.new(200) { |i| i / 7 % 2 == 0 ? 100 : 900 }
    whole = times(Light::Reader.new(Values.new(*values), clock: Clock.new, interval: 1000).read(200))
    reader = Light::Reader.new(Values.new(*values), clock: Clock.new, interval: 1000)
    pieces = ""
    [1, 2, 3, 50, 144].each { |count| pieces << reader.read(count) }
    assert_equal whole, times(pieces)
  end

  def test_the_time_between_two_reads_counts
    clock = Clock.new
    reader = Light::Reader.new(Values.new(100, 900, 900, 100), clock: clock, interval: 1000)
    got = reader.read(2)
    clock.now += 50_000
    got << reader.read(2)
    assert_equal [-1000, 51_010], times(got)
  end

  def test_the_longest_times
    clock = Clock.new
    reader = Light::Reader.new(Values.new(100), clock: clock, interval: 1000)
    got = reader.read(1)
    3.times do
      clock.now += 1_500_000_000
      got << reader.read(1)
    end
    assert(got == blinks(-1_000_000_000, -1_000_000_000, -1_000_000_000))
    state = LightKernel.init(100, 1_000_000)
    readings = LightKernel.reading(600_000_000, 1) * 3
    out = LightKernel.step(state, readings)
    assert(out.byteslice(state.bytesize, 100) == blinks(-600_000_000, -600_000_000, -600_000_000))
  end

  def test_the_gpio_the_adc_and_the_clock_of_picoruby_fit
    Light::Writer.new(GPIO.new(5, GPIO::OUT), clock: Machine).write(blinks(-1000, 2000, -1000))
    got = times(Light::Reader.new(ADC.new(8), clock: Machine, interval: 500).read(5))
    assert_equal 1, got.size
    assert(got[0] <= -2000)
  end

  def test_settings_that_cannot_work_raise
    [{ interval: 0 }, { contrast: 0 }, { contrast: 65_536 }, { memory: 63 }, { memory: 1_000_000_001 }].each do |settings|
      assert_raise(ArgumentError) { Light::Reader.new(Values.new(0), clock: Clock.new, **{ interval: 1000 }.merge(settings)) }
    end
    assert_raise(ArgumentError) { Light::Reader.new(Values.new(0), clock: Clock.new, interval: 1000).read(0) }
  end

  def test_the_shortest_times_of_the_led
    clock = Clock.new(1)
    led = LED.new(clock)
    Light::Writer.new(led, clock: clock).write(blinks(1, 0, -1, 0, 1))
    assert_equal [1, 0, 0, 0, 1, 0], led.writes.map { |write| write[1] }
  end

  def test_the_ends_of_the_settings
    { interval: 1, contrast: 1, memory: 64 }.each { |key, value| assert_equal "", first_read(key => value) }
    { contrast: 65_535, memory: 1_000_000_000 }.each { |key, value| assert_equal "", first_read(key => value) }
  end

  # What the first reading gives: there is no time before it.
  def first_read(settings)
    Light::Reader.new(Values.new(0), clock: Clock.new, **{ interval: 1000 }.merge(settings)).read(1)
  end

  # The blinks of +pairs+ of microseconds and a value.
  def step(state, *pairs)
    out = LightKernel.step(state, pairs.map { |time, value| LightKernel.reading(time, value) }.join)
    out.byteslice(state.bytesize, out.bytesize)
  end

  def test_the_shortest_and_the_longest_times
    state = LightKernel.init(100, 1_000_000_000)
    assert(step(state, [0, 0], [1, 900], [1, 0], [1, 0]) == blinks(-1, 1, -1))
    assert(step(state, [0, 0], [600_000_000, 0], [400_000_000, 0]) == blinks(-1_000_000_000))
    assert(step(state, [0, 0], [600_000_000, 0], [400_000_001, 0]) == blinks(-600_000_000, -400_000_001))
    assert(step(LightKernel.init(1, 1_000_000_000), [0, 0], [1, 60_000], [600_000_000, 60_000], [400_000_001, 60_000]) ==
           blinks(-1, 600_000_000, 400_000_001))
  end

  def test_the_lines_to_the_reading
    state = LightKernel.init(100, 1_000_000_000)
    # with 0 and 800 the lines are at 500 and 300
    assert(step(state, [0, 0], [1, 800], [1, 300], [1, 299], [1, 500], [1, 501], [1, 0]) == blinks(-1, 2, -2, 1))
    # 1000 is less than a contrast of 1001
    assert(step(LightKernel.init(1001, 1_000_000_000), [0, 0], [1, 1000], [1, 0]) == blinks(-2))
    assert(step(LightKernel.init(1000, 1_000_000_000), [0, 0], [1, 1000], [1, 0]) == blinks(-1, 1))
  end

  def test_how_the_brightest_and_the_darkest_approach
    # parts of 1000 microseconds; after n of them 6400 is 6400 * (63 / 64)**n above the darkest
    state = LightKernel.init(3200, 64_000)
    light = Array.new(60) { [1000, 6400] }
    # 45 parts leave less than a half, whether they come one by one, two by two or at once
    assert(step(state, [0, 0], *light, [1000, 0]) == blinks(-1000, 45_000, -15_000))
    assert(step(state, [0, 0], [1000, 6400], *Array.new(30) { [2000, 6400] }) == blinks(-1000, 46_000, -14_000))
    assert(step(state, [0, 0], [1000, 6400], [44_999, 6400], [1, 6400], [1, 6400]) == blinks(-1000, 45_000, -1))
    # down to a tenth, 147 parts
    assert(step(LightKernel.init(640, 64_000), [0, 0], *Array.new(200) { [1000, 6400] }) == blinks(-1000, 147_000, -52_000))
    # a long time leaves nothing
    assert(step(state, [0, 0], [1000, 6400], [900_000_000, 6400], [1, 6400]) == blinks(-1000, 900_000_000, -1))
  end

  def test_readings_one_by_one_are_as_all_at_once
    # of less than a part each
    one_by_one(LightKernel.init(3200, 64_000), [[0, 0], *Array.new(100) { [600, 6400] }])
    one_by_one(LightKernel.init(100, 100_000), Array.new(400) { |i| [700 + i % 7 * 100, i * 37 % 300 + (i / 40 % 2 == 0 ? 0 : 1500)] })
  end

  def one_by_one(state, pairs)
    whole = step(state, *pairs)
    size = state.bytesize
    pieces = ""
    pairs.each do |time, value|
      out = LightKernel.step(state, LightKernel.reading(time, value))
      state = out.byteslice(0, size)
      pieces << out.byteslice(size, out.bytesize)
    end
    assert_equal times(whole), times(pieces)
    assert(times(whole).size > 2)
  end

  def test_numbers_of_four_bytes
    [["\x04\x03\x02\x01", 0x01020304], ["\xFF\xFF\xFF\xFF", -1], ["\xC0\x7E\x4E\x3B", 995_000_000],
     ["\x40\x81\xB1\xC4", -995_000_000], ["\xC0\x99\x05\x3C", 1_000_000_000], ["\x40\x66\xFA\xC3", -1_000_000_000],
     ["\xFF\xFF\xFF\x7F", 1_000_000_000], ["\x00\x00\x00\x80", -1_000_000_000]].each do |bytes, value|
      assert_equal value, LightKernel.time_at("1234" + bytes, 1)
    end
  end
end
