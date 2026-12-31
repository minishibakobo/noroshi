# The computation of picoruby-morse: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is. No value leaves -2**30...2**30.
#
# Times are counted in dots. Sent, a dash is 3 dots long, and the darkness is 1 within a character, 3
# after it and 7 for a space. Read, light is a dash from 2 dots on and no signal from 5 on, and
# darkness ends a character from 2 on and is a space from 5 on. A level that lasts less than half a
# dot is no change: its time counts for the level around it. A decoder's state is a String of 9
# signed 32-bit little-endian integers:
#   0  a dot in microseconds
#   1  the level, 1 for on
#   2  microseconds at this level, up to 7 dots
#   3  microseconds of the other level since this one was last seen
#   4  the code of the character so far, 1 for none, 0 for one that no character has
#   5  1 after a character
#   6  1 after a character and a space
#   7  bytes held of a time that was cut
#   8  those bytes
module MorseKernel
  STATE_SIZE = 36

  # The longest time, in microseconds.
  LONGEST = 1_000_000_000

  # The codes of the characters 32 to 90 in ITU-R M.1677-1: a 1, then 0 for each dot and 1 for each
  # dash. 0 is no code.
  CODES = [
    0, 0, 82, 0, 0, 0, 0, 94, 54, 109, 0, 42, 115, 97, 85, 50,
    63, 47, 39, 35, 33, 32, 48, 56, 60, 62, 120, 0, 0, 49, 0, 76,
    90, 5, 24, 26, 12, 2, 18, 14, 16, 4, 23, 13, 20, 7, 6, 15,
    22, 29, 10, 8, 3, 9, 17, 11, 25, 27, 28
  ]

  # The index of the first byte of +text+ that is neither a space nor has a code, or -1.
  #: (String) -> Integer
  def self.unknown(text)
    size = text.bytesize
    i = 0
    while i < size
      byte = text.getbyte(i)
      return i if byte != 32 && code_of(byte) == 0

      i += 1
    end
    -1
  end

  # The code of the character +byte+, or 0.
  #: (Integer) -> Integer
  def self.code_of(byte)
    byte -= 32 if byte >= 97 && byte <= 122
    byte >= 32 && byte <= 90 ? CODES[byte - 32] : 0
  end

  # The character of +code+, or * for a code of none.
  #: (Integer) -> String
  def self.character(code)
    i = 0
    while code > 1 && i < 59
      if CODES[i] == code
        out = "\0" * 1
        out.setbyte(0, i + 32)
        return out
      end
      i += 1
    end
    "*"
  end

  #: (String, Integer) -> String
  def self.encode(text, wpm)
    dot = 1_200_000 / wpm
    size = text.bytesize
    # up to 6 dots and dashes a character, with a time of light and one of darkness each
    out = "\0" * (size * 48)
    words = 0
    i = 0
    while i < size
      # 0 for a space before the text, which has nothing to send
      code = code_of(text.getbyte(i))
      i += 1
      gap = i == size ? 7 : 3
      while i < size && text.getbyte(i) == 32
        gap = 7
        i += 1
      end
      bit = 64
      bit >>= 1 while bit > code
      bit >>= 1
      while bit > 0
        put(out, words, code & bit == 0 ? dot : dot * 3)
        bit >>= 1
        put(out, words + 1, bit > 0 ? -dot : -dot * gap)
        words += 2
      end
    end
    out.byteslice(0, words * 4)
  end

  #: (Integer) -> String
  def self.init(wpm)
    state = "\0" * STATE_SIZE
    put(state, 0, 1_200_000 / wpm)
    put(state, 4, 1)
    state
  end

  # Takes +blinks+ and returns the new state, then the text read.
  #: (String, String) -> String
  def self.step(state, blinks)
    st = state.byteslice(0, STATE_SIZE)
    dot = get(st, 0)
    level = get(st, 1)
    lasted = get(st, 2)
    other = get(st, 3)
    code = get(st, 4)
    begun = get(st, 5)
    space = get(st, 6)

    input = st.byteslice(32, get(st, 7)) + blinks
    words = input.bytesize / 4
    text = String.new
    i = 0
    while i < words
      time = get(input, i)
      i += 1
      next if time == 0

      on = time > 0 ? 1 : 0
      time = -time if time < 0
      if on == level
        lasted += other + time
        other = 0
      else
        other += time
        next if other * 2 < dot

        if level == 1
          if lasted >= dot * 5 || code == 0 || code > 63
            code = 0
          else
            code = code * 2 + (lasted >= dot * 2 ? 1 : 0)
          end
        end
        level = on
        lasted = other
        other = 0
      end
      lasted = dot * 7 if lasted > dot * 7
      next if level == 1

      if code != 1 && lasted >= dot * 2
        text << " " if space == 1
        text << character(code)
        code = 1
        begun = 1
        space = 0
      end
      space = 1 if begun == 1 && lasted >= dot * 5
    end

    held = input.bytesize - words * 4
    put(st, 1, level)
    put(st, 2, lasted)
    put(st, 3, other)
    put(st, 4, code)
    put(st, 5, begun)
    put(st, 6, space)
    put(st, 7, held)
    put(st, 8, 0)
    i = 0
    while i < held
      st.setbyte(32 + i, input.getbyte(words * 4 + i))
      i += 1
    end
    st + text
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
