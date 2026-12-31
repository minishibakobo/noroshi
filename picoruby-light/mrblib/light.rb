module Light
  # The longest time in a String of blinks, in microseconds.
  # @private
  LONGEST = 1_000_000_000

  class Writer
    # +led+ needs write(0 or 1), as a GPIO has, and +clock+ uptime_us, as Machine has.
    def initialize(led, clock:)
      @led = led
      @clock = clock
    end

    # Shows +blinks+, returns when they are over and leaves the light off.
    def write(blinks)
      count = blinks.bytesize / 4
      at = @clock.uptime_us
      i = 0
      while i < count
        time = LightKernel.time_at(blinks, i)
        @led.write(time > 0 ? 1 : 0)
        # each change is timed from the start, so no delay adds up
        at += time < 0 ? -time : time
        nil while @clock.uptime_us < at
        i += 1
      end
      @led.write(0)
      nil
    end
  end

  class Reader
    # +adc+ needs read_raw, as an ADC has, with more light as a larger number, and +clock+
    # uptime_us, as Machine has. Takes a reading every +interval+ microseconds.
    def initialize(adc, clock:, interval:, contrast: 100, memory: 1_000_000)
      raise ArgumentError, "interval must be 1 or more" if interval < 1
      raise ArgumentError, "contrast must be 1..65535" if contrast < 1 || contrast > 65535
      raise ArgumentError, "memory must be 64..#{LONGEST}" if memory < 64 || memory > LONGEST

      @adc = adc
      @clock = clock
      @interval = interval
      @last = nil
      @state = LightKernel.init(contrast, memory)
    end

    # Takes +count+ readings and returns the blinks seen in them.
    def read(count)
      raise ArgumentError, "count must be 1 or more" if count < 1

      readings = ""
      count.times { readings << next_reading }
      out = LightKernel.step(@state, readings)
      size = @state.bytesize
      @state = out.byteslice(0, size)
      out.byteslice(size, out.bytesize - size)
    end

    private

    # Waits until the interval since the last reading is over and takes one.
    def next_reading
      last = @last
      now = @clock.uptime_us
      if last
        now = @clock.uptime_us while now - last < @interval
        elapsed = now - last
        elapsed = LONGEST if elapsed > LONGEST
      else
        elapsed = 0
      end
      @last = now
      LightKernel.reading(elapsed, @adc.read_raw)
    end
  end
end
