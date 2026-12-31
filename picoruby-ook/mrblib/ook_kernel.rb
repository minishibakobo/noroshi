# The computation of picoruby-ook: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is. No value leaves -2**30...2**30.
#
# A demodulator reads a bit at each time the light has kept its level for a half, one and a half,
# two and a half... bits, and starts anew with each change. A level that lasts less than half a bit
# is no change: its time counts for the level around it. The state is a String of 9 signed 32-bit
# little-endian integers:
#   0  baud
#   1  the most equal bits in a row
#   2  the level, 1 for on
#   3  bits read at this level
#   4  microseconds until the next bit is read
#   5  the part of a microsecond that the bits of this level are behind, in 1 / baud
#   6  microseconds of the other level since this one was last seen
#   7  bytes held of a time that was cut
#   8  those bytes
module OOKKernel
  STATE_SIZE = 36

  # The longest time, in microseconds.
  LONGEST = 1_000_000_000

  #: (String, Integer) -> String
  def self.modulate(bits, baud)
    whole = 1_000_000 / baud
    rest = 1_000_000 % baud
    count = bits.bytesize
    out = "\0" * (count * 4)
    words = 0
    time = 0
    behind = 0
    i = 0
    while i < count
      on = bits.getbyte(i) == 1
      time += whole
      behind += rest
      if behind >= baud
        behind -= baud
        time += 1
      end
      i += 1
      if i == count || (bits.getbyte(i) == 1) != on || time > LONGEST - 1_000_000
        put(out, words, on ? time : -time)
        words += 1
        time = 0
      end
    end
    out.byteslice(0, words * 4)
  end

  #: (Integer, Integer) -> String
  def self.init(baud, max_run)
    state = "\0" * STATE_SIZE
    put(state, 0, baud)
    put(state, 1, max_run)
    put(state, 4, 500_000 / baud)
    state
  end

  # Takes +blinks+ and returns the new state, then the bits read.
  #: (String, String) -> String
  def self.step(state, blinks)
    st = state.byteslice(0, STATE_SIZE)
    baud = get(st, 0)
    max_run = get(st, 1)
    level = get(st, 2)
    count = get(st, 3)
    left = get(st, 4)
    behind = get(st, 5)
    other = get(st, 6)
    whole = 1_000_000 / baud
    rest = 1_000_000 % baud
    half = 500_000 / baud

    input = st.byteslice(32, get(st, 7)) + blinks
    words = input.bytesize / 4
    bits = String.new
    i = 0
    while i < words
      time = get(input, i)
      i += 1
      next if time == 0

      on = time > 0 ? 1 : 0
      time = -time if time < 0
      if on == level
        left -= other
        left -= time
        other = 0
      else
        other += time
        next if other < half

        level = on
        count = 0
        left = half - other
        behind = 0
        other = 0
      end
      while left <= 0 && count < max_run
        bits << (level == 1 ? "\1" : "\0")
        count += 1
        left += whole
        behind += rest
        if behind >= baud
          behind -= baud
          left += 1
        end
      end
      left = 0 if count == max_run
    end

    held = input.bytesize - words * 4
    put(st, 2, level)
    put(st, 3, count)
    put(st, 4, left)
    put(st, 5, behind)
    put(st, 6, other)
    put(st, 7, held)
    put(st, 8, 0)
    i = 0
    while i < held
      st.setbyte(32 + i, input.getbyte(words * 4 + i))
      i += 1
    end
    st + bits
  end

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
