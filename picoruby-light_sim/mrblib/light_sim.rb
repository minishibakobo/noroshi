module LightSim
  # The same numbers on every VM for the same seed: Marsaglia's multiply-with-carry.
  class Random
    def initialize(seed)
      raise ArgumentError, "seed must be 1..1000000000" if seed < 1 || seed > 1_000_000_000

      @state = 362_436_069 ^ seed
      @normal = nil
    end

    # An Integer of 0..65535.
    def next16
      @state = 18_000 * (@state & 65_535) + (@state >> 16)
      @state & 65_535
    end

    # A number of a normal distribution with a mean of 0 and an RMS of 1024, one of 4096 made once.
    def normal
      unless @normal
        @normal = []
        4096.times do
          sum = -393_210
          12.times { sum += next16 }
          @normal << (sum >> 6)
        end
      end
      @normal[next16 & 4095]
    end
  end

  # Stands in for Machine. No time passes but by looking at it.
  class Clock
    # The true time in microseconds.
    attr_reader :time

    # +step+ microseconds pass with each look, for what a program does between two. +ppm+ is how many
    # millionths it is fast. The program stands still for +stall+ microseconds at random, on average
    # every +stall_every+.
    def initialize(step: 20, ppm: 0, stall: 0, stall_every: 100_000, seed: 1)
      raise ArgumentError, "step must be 1 or more" if step < 1

      @random = Random.new(seed)
      @step = step
      @ppm = ppm
      @stall = stall
      @stall_every = stall_every
      @time = 0
      @stall_at = next_stall
    end

    def uptime_us
      @time += @step
      if @stall > 0 && @time >= @stall_at
        @time += @stall
        @stall_at = next_stall
      end
      @time + @time / 1000 * @ppm / 1000
    end

    private

    def next_stall
      @time + (@random.next16 >> 6) * (@stall_every / 512)
    end
  end

  # Stands in for a GPIO with an LED, and remembers how it was lit.
  class LED
    def initialize(clock:)
      @clock = clock
      @level = 0
      @since = clock.time
      @blinks = ""
    end

    def write(value)
      level = value == 0 ? 0 : 1
      if level != @level
        remember
        @level = level
      end
      0
    end

    # The light from the beginning until now.
    def blinks
      remember
      @blinks + ""
    end

    private

    def remember
      time = @clock.time - @since
      return if time == 0

      @since = @clock.time
      time = -time if @level == 0
      word = "\0" * 4
      4.times { |i| word.setbyte(i, (time >> (8 * i)) & 255) }
      @blinks << word
    end
  end

  # Stands in for an ADC with a light sensor that sees +blinks+ from the time 0 on, then darkness.
  class Sensor
    # Readings are 0..+full+:
    # - +dark+ without the light, and +light+ more with it
    # - +rise+, +fall+: the time constants of the sensor in microseconds
    # - +flicker+, +flicker_hz+: a lamp that adds 0 to +flicker+, that often a second
    # - +lamp+, +lamp_at+: a steady lamp of that brightness, lit at that time in microseconds
    # - +noise+: the RMS of white noise
    def initialize(blinks, clock:, seed: 1, full: 4095, dark: 200, light: 1000, rise: 0, fall: 0,
                   flicker: 0, flicker_hz: 100, lamp: 0, lamp_at: 0, noise: 0)
      @blinks = blinks
      @clock = clock
      @random = Random.new(seed)
      @full = full
      @dark = dark
      @light = light * 256
      @rise = rise
      @fall = fall
      @flicker = flicker
      @period = 1_000_000 / flicker_hz
      @lamp = lamp
      @lamp_at = lamp_at
      @noise = noise
      @index = 0
      @left = 0
      @on = false
      @seen = 0
      @now = 0
    end

    def read_raw
      now = @clock.time
      see(now - @now)
      @now = now
      v = @dark + (@seen + 128) / 256
      if @flicker > 0
        # a parabola, close to the arch of a rectified sine
        phase = now % @period * 1024 / @period
        v += (phase * (1024 - phase) >> 10) * @flicker / 256
      end
      v += @lamp if now >= @lamp_at
      v += @random.normal * @noise / 1024 if @noise > 0
      v = 0 if v < 0
      v = @full if v > @full
      v
    end

    private

    # Lets +time+ microseconds of the blinks pass.
    def see(time)
      while time > 0
        next_blink while @left == 0 && @index * 4 < @blinks.bytesize
        part = @left > 0 && @left < time ? @left : time
        settle(part)
        time -= part
        @left -= part if @left > 0
        @on = false if @left == 0
      end
    end

    def next_blink
      i = @index * 4
      high = @blinks.getbyte(i + 3)
      high -= 256 if high > 127
      time = @blinks.getbyte(i) + (@blinks.getbyte(i + 1) << 8) + (@blinks.getbyte(i + 2) << 16) + high * 16_777_216
      @on = time > 0
      @left = time < 0 ? -time : time
      @index += 1
    end

    # Brings the sensor +time+ microseconds nearer to the light it sees, in steps of 1/8 of its time
    # constant.
    def settle(time)
      goal = @on ? @light : 0
      constant = goal > @seen ? @rise : @fall
      if time >= constant * 10
        @seen = goal
        return
      end
      most = constant / 8 + 1
      while time > 0
        part = time < most ? time : most
        @seen += (goal - @seen) * part / constant
        time -= part
      end
    end
  end
end
