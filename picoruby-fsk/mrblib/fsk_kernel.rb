# The computation of picoruby-fsk: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is. No value leaves -2**30...2**30.
#
# A demodulator cuts a bit into 8 slots. In each slot it correlates the samples with a sine and a
# cosine of both tones, and after each slot it compares the tones over the last 8 slots, one bit
# long. An echo that comes soon after may leave one tone always weaker than the other. It then learns how
# strong both are and weighs them alike. Its state is a String of 66 signed 32-bit little-endian integers:
#   0-4    sample rate, baud, mark, space, squelch
#   5-6    phase of the mark and of the space reference, 0...sample rate
#   7      time in the slot: a sample adds baud * 8, and the slot ends at the sample rate
#   8      the slot to replace next
#   9      time in the bit, 0...256; a bit is read at 128, where the window holds that bit alone
#   10     the last decision
#   11     slots with a tone, less those without, 0..16
#   12     1 while there is a carrier
#   13     1 until the first change of tone under this carrier
#   14     1 + the low byte of a sample cut in two, or 0
#   15-19  this slot: mark sine, mark cosine, space sine, space cosine, loudness
#   20-59  the last 8 slots, 5 values each
#   60-61  the least and the most that the mark tone had at its strongest between two changes of tone,
#          under this carrier, or 0 before it was heard
#   62-63  the same of the space tone
#   64     the strongest since the last change of tone
#   65     slots since then, 0..16
module FSKKernel
  STATE_SIZE = 264

  # One period of a sine in 64 steps, as 16-bit and as 8-bit integers.
  SINE16 = [
    0, 3212, 6393, 9512, 12539, 15446, 18204, 20787, 23170, 25329, 27245, 28898, 30273, 31356, 32137, 32609,
    32767, 32609, 32137, 31356, 30273, 28898, 27245, 25329, 23170, 20787, 18204, 15446, 12539, 9512, 6393, 3212,
    0, -3212, -6393, -9512, -12539, -15446, -18204, -20787, -23170, -25329, -27245, -28898, -30273, -31356, -32137, -32609,
    -32767, -32609, -32137, -31356, -30273, -28898, -27245, -25329, -23170, -20787, -18204, -15446, -12539, -9512, -6393, -3212
  ]
  SINE8 = [
    0, 13, 25, 37, 49, 60, 71, 81, 91, 99, 106, 113, 118, 122, 126, 127,
    127, 127, 126, 122, 118, 113, 106, 99, 91, 81, 71, 60, 49, 37, 25, 13,
    0, -13, -25, -37, -49, -60, -71, -81, -91, -99, -106, -113, -118, -122, -126, -127,
    -127, -127, -126, -122, -118, -113, -106, -99, -91, -81, -71, -60, -49, -37, -25, -13
  ]

  #: (String, Integer, Integer, Integer, Integer, Integer) -> String
  def self.modulate(bits, sample_rate, baud, mark, space, amplitude)
    sine = SINE16
    count = bits.bytesize
    samples = count / baud * sample_rate + (count % baud * sample_rate + baud - 1) / baud
    out = "\0" * (samples * 2)
    phase = 0
    clock = 0
    at = 0
    i = 0
    while i < count
      tone = bits.getbyte(i) == 1 ? mark : space
      while clock < sample_rate
        v = (sine[phase * 64 / sample_rate] * amplitude) >> 15
        out.setbyte(at, v & 255)
        out.setbyte(at + 1, (v >> 8) & 255)
        at += 2
        phase += tone
        phase -= sample_rate if phase >= sample_rate
        clock += baud
      end
      clock -= sample_rate
      i += 1
    end
    out
  end

  #: (Integer, Integer, Integer, Integer, Integer) -> String
  def self.init(sample_rate, baud, mark, space, squelch)
    state = "\0" * STATE_SIZE
    put(state, 0, sample_rate)
    put(state, 1, baud)
    put(state, 2, mark)
    put(state, 3, space)
    put(state, 4, squelch)
    state
  end

  # Takes +pcm+ and returns the new state, then the bits read.
  #: (String, String) -> String
  def self.step(state, pcm)
    rate = get(state, 0)
    slot_step = get(state, 1) * 8
    mark = get(state, 2)
    space = get(state, 3)
    squelch = get(state, 4)
    mark_phase = get(state, 5)
    space_phase = get(state, 6)
    clock = get(state, 7)
    pos = get(state, 8)
    time = get(state, 9)
    last = get(state, 10)
    tone_slots = get(state, 11)
    carrier = get(state, 12)
    fresh = get(state, 13)
    held = get(state, 14)
    ms = get(state, 15)
    mc = get(state, 16)
    ss = get(state, 17)
    sc = get(state, 18)
    loud = get(state, 19)
    mark_low = get(state, 60)
    mark_high = get(state, 61)
    space_low = get(state, 62)
    space_high = get(state, 63)
    peak = get(state, 64)
    run = get(state, 65)
    ring = Array.new(40, 0)
    sums = [0, 0, 0, 0, 0]
    i = 0
    while i < 40
      v = get(state, 20 + i)
      ring[i] = v
      sums[i % 5] += v
      i += 1
    end

    sine = SINE8
    bits = String.new
    size = pcm.bytesize
    # a byte held from the last call stands at -1
    i = held > 0 ? -1 : 0
    while i + 1 < size
      x = (i < 0 ? held - 1 : pcm.getbyte(i)) + (pcm.getbyte(i + 1) << 8)
      x -= 65536 if x > 32767
      i += 2
      p = mark_phase * 64 / rate
      ms += x * sine[p]
      mc += x * sine[(p + 16) & 63]
      p = space_phase * 64 / rate
      ss += x * sine[p]
      sc += x * sine[(p + 16) & 63]
      loud += x < 0 ? -x : x
      mark_phase += mark
      mark_phase -= rate if mark_phase >= rate
      space_phase += space
      space_phase -= rate if space_phase >= rate
      clock += slot_step
      next if clock < rate

      clock -= rate
      replace(ring, sums, pos, ms >> 7)
      replace(ring, sums, pos + 1, mc >> 7)
      replace(ring, sums, pos + 2, ss >> 7)
      replace(ring, sums, pos + 3, sc >> 7)
      replace(ring, sums, pos + 4, loud)
      pos = pos == 35 ? 0 : pos + 5
      ms = 0
      mc = 0
      ss = 0
      sc = 0
      loud = 0

      m = magnitude(sums[0], sums[1])
      s = magnitude(sums[2], sums[3])
      total = sums[4]
      strong = m > s ? m : s
      # strong / total is about 78% for a pure tone
      if total > 64 && (strong >> 4) * 100 > (total >> 4) * squelch
        tone_slots += 1 if tone_slots < 16
      elsif tone_slots > 0
        tone_slots -= 1
      end
      if carrier == 0
        if tone_slots >= 8
          carrier = 1
          fresh = 1
          mark_high = 0
          space_high = 0
          peak = 0
          run = 0
          last = m > s ? 1 : 0
          time = 0
        end
      elsif tone_slots == 0
        carrier = 0
      end
      next if carrier == 0

      bit = louder?(m, s, mark_low, mark_high, space_low, space_high) ? 1 : 0
      if bit != last
        # a short run is noise at a change of tone, and tells nothing of the tone
        if run >= 3
          if last == 1
            mark_low = peak if mark_high == 0 || peak < mark_low
            mark_high = peak if peak > mark_high
          else
            space_low = peak if space_high == 0 || peak < space_low
            space_high = peak if peak > space_high
          end
        end
        peak = 0
        run = 0
        if fresh == 1
          time = 0
          fresh = 0
        else
          late = time >= 128 ? time - 256 : time
          time = (time - (late >> 2)) & 255
        end
        last = bit
      end
      strong = bit == 1 ? m : s
      peak = strong if strong > peak
      run += 1 if run < 16
      bits << (bit == 1 ? "\1" : "\0") if time < 128 && time + 32 >= 128
      time = (time + 32) & 255
    end
    if i < size
      held = 1 + pcm.getbyte(i) if i >= 0
    else
      held = 0
    end

    st = state.byteslice(0, STATE_SIZE)
    put(st, 5, mark_phase)
    put(st, 6, space_phase)
    put(st, 7, clock)
    put(st, 8, pos)
    put(st, 9, time)
    put(st, 10, last)
    put(st, 11, tone_slots)
    put(st, 12, carrier)
    put(st, 13, fresh)
    put(st, 14, held)
    put(st, 15, ms)
    put(st, 16, mc)
    put(st, 17, ss)
    put(st, 18, sc)
    put(st, 19, loud)
    put(st, 60, mark_low)
    put(st, 61, mark_high)
    put(st, 62, space_low)
    put(st, 63, space_high)
    put(st, 64, peak)
    put(st, 65, run)
    i = 0
    while i < 40
      put(st, 20 + i, ring[i])
      i += 1
    end
    st + bits
  end

  #: (String) -> bool
  def self.carrier?(state) = get(state, 12) == 1

  # Whether the mark tone of the strength +m+ is louder than the space tone of the strength +s+. If
  # one of them was always more than twice as strong so far, each counts against its own level. A later
  # echo changes the strength of both tones from one time to the next, and is left alone.
  #: (Integer, Integer, Integer, Integer, Integer, Integer) -> bool
  def self.louder?(m, s, mark_low, mark_high, space_low, space_high)
    return m > s if mark_high == 0 || space_high == 0

    if mark_low >> 1 > space_high
      m > (s >> 4) * weight(mark_low + mark_high, space_low + space_high)
    elsif space_low >> 1 > mark_high
      (m >> 4) * weight(space_low + space_high, mark_low + mark_high) > s
    else
      m > s
    end
  end

  # How often the level +strong+ has the level +weak+, in sixteenths, up to 8 times.
  #: (Integer, Integer) -> Integer
  def self.weight(strong, weak)
    weight = strong / ((weak >> 4) + 1)
    weight > 128 ? 128 : weight
  end

  # Puts +v+ in the ring in place of the value 8 slots old, and keeps the sum.
  #: (Array[Integer], Array[Integer], Integer, Integer) -> void
  def self.replace(ring, sums, at, v)
    sums[at % 5] += v - ring[at]
    ring[at] = v
    nil
  end

  # The length of (a, b), within 3% and without a square root.
  #: (Integer, Integer) -> Integer
  def self.magnitude(a, b)
    a = -a if a < 0
    b = -b if b < 0
    if a < b
      c = a
      a = b
      b = c
    end
    a > 2 * b + b / 2 ? a + (b >> 3) : ((a * 7) >> 3) + (b >> 1)
  end

  #: (String, Integer) -> Integer
  def self.get(s, word)
    i = word * 4
    high = s.getbyte(i + 3)
    high -= 256 if high > 127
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
