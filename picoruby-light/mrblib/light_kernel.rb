# The computation of picoruby-light: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is. No value leaves -2**30...2**30.
#
# A reader remembers the brightest and the darkest reading and lets the two approach each other, so
# they follow the light around. It is on above the middle of them and off below, with a quarter of
# their distance between the two lines, and always off while the distance is below the contrast. Its
# state is a String of 7 signed 32-bit little-endian integers, brightness in 1/256 of a reading:
#   0  contrast
#   1  1/64 of the memory in microseconds: after each, the two are 1/64 nearer from either side
#   2  the level, 1 for on
#   3  the brightest
#   4  the darkest
#   5  microseconds since the two last approached
#   6  1 after the first reading
module LightKernel
  STATE_SIZE = 28

  # The longest time, in microseconds.
  LONGEST = 1_000_000_000

  #: (Integer, Integer) -> String
  def self.init(contrast, memory)
    state = "\0" * STATE_SIZE
    put(state, 0, contrast * 256)
    put(state, 1, memory / 64)
    state
  end

  # One reading: +value+, 0..65535, taken +elapsed+ microseconds after the one before.
  #: (Integer, Integer) -> String
  def self.reading(elapsed, value)
    out = "\0" * 8
    put(out, 0, elapsed)
    put(out, 1, value)
    out
  end

  # Takes +readings+ and returns the new state, then the blinks. The time before a reading has the
  # level of the reading before it.
  #: (String, String) -> String
  def self.step(state, readings)
    contrast = get(state, 0)
    part = get(state, 1)
    level = get(state, 2)
    high = get(state, 3)
    low = get(state, 4)
    age = get(state, 5)
    begun = get(state, 6)
    count = readings.bytesize / 8
    out = "\0" * (count * 8 + 4)
    words = 0
    span = 0
    i = 0
    while i < count
      time = get(readings, i * 2)
      value = get(readings, i * 2 + 1) * 256
      i += 1
      if begun == 0
        high = value
        low = value
        begun = 1
      end

      if span > LONGEST - time
        put(out, words, level == 1 ? span : -span)
        words += 1
        span = 0
      end
      span += time

      age += time
      while age >= part
        age -= part
        near = (high - low) / 64
        high -= near
        low += near
        # a long time without a reading counts as light of this value
        high = value if value > high
        low = value if value < low
        age = 0 if near == 0
      end
      high = value if value > high
      low = value if value < low

      swing = high - low
      middle = (high + low) / 2
      on = level
      if swing < contrast
        on = 0
      elsif value > middle + swing / 8
        on = 1
      elsif value < middle - swing / 8
        on = 0
      end
      if on != level
        if span > 0
          put(out, words, level == 1 ? span : -span)
          words += 1
        end
        span = 0
        level = on
      end
    end
    if span > 0
      put(out, words, level == 1 ? span : -span)
      words += 1
    end

    st = state.byteslice(0, STATE_SIZE)
    put(st, 2, level)
    put(st, 3, high)
    put(st, 4, low)
    put(st, 5, age)
    put(st, 6, begun)
    st + out.byteslice(0, words * 4)
  end

  # The time +i+ of +blinks+.
  #: (String, Integer) -> Integer
  def self.time_at(blinks, i) = get(blinks, i)

  # The integer +word+ of +s+. One far beyond LONGEST becomes LONGEST.
  #: (String, Integer) -> Integer
  def self.get(s, word)
    i = word * 4
    high = s.getbyte(i + 3)
    high -= 256 if high > 127
    return LONGEST if high > 59
    return -LONGEST if high < -60

    s.getbyte(i) + (s.getbyte(i + 1) << 8) + (s.getbyte(i + 2) << 16) + high * 16777216
  end

  #: (String, Integer, Integer) -> void
  def self.put(s, word, v)
    i = word * 4
    s.setbyte(i, v & 255)
    s.setbyte(i + 1, (v >> 8) & 255)
    s.setbyte(i + 2, (v >> 16) & 255)
    s.setbyte(i + 3, (v >> 24) & 255)
    nil
  end
end
