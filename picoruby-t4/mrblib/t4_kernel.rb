# The computation of picoruby-t4: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is. It follows ITU-T T.4 in one dimension.
#
# A row is the lengths of its runs, white first, each as a code of 2 to 13 bits. No codes together have
# the 11 0s and a 1 that mark where a row begins, so damage ends at the next mark.
#
# A decoder's state is 10 little-endian integers of 2 bytes, the row so far and the last good one:
#   0  dots of a row
#   1  0 before the first mark
#   2  the code so far, after a 1
#   3  0s in a row
#   4  dots so far
#   5  1 in a black run
#   6  1 after a code for a multiple of 64, which another of the same colour follows
#   7  1 if the row is wrong
#   8  marks with nothing between them, up to 3
#   9  1 if there was a 1 since the last mark
module T4Kernel
  ROW = 20

  # The code for each run, after a 1 that tells its length: 0 to 63, and then multiples of 64. The
  # sorted ones are to look up a code, and the steps tell which run each of them is for.
  WHITE = [
    309, 71, 23, 24, 27, 28, 30, 31, 51, 52, 39, 40, 72, 67, 116, 117, 106, 107, 167, 140, 136, 151, 131, 132, 168,
    171, 147, 164, 152, 258, 259, 282, 283, 274, 275, 276, 277, 278, 279, 296, 297, 298, 299, 300, 301, 260, 261,
    266, 267, 338, 339, 340, 341, 292, 293, 344, 345, 346, 347, 330, 331, 306, 307, 308, 59, 50, 87, 183, 310, 311,
    356, 357, 360, 359, 716, 717, 722, 723, 724, 725, 726, 727, 728, 729, 730, 731, 664, 665, 666, 88, 667, 2056,
    2060, 2061, 4114, 4115, 4116, 4117, 4118, 4119, 4124, 4125, 4126, 4127
  ]
  WHITE_SORTED = [
    23, 24, 27, 28, 30, 31, 39, 40, 50, 51, 52, 59, 67, 71, 72, 87, 88, 106, 107, 116, 117, 131, 132, 136, 140,
    147, 151, 152, 164, 167, 168, 171, 183, 258, 259, 260, 261, 266, 267, 274, 275, 276, 277, 278, 279, 282, 283,
    292, 293, 296, 297, 298, 299, 300, 301, 306, 307, 308, 309, 310, 311, 330, 331, 338, 339, 340, 341, 344, 345,
    346, 347, 356, 357, 359, 360, 664, 665, 666, 667, 716, 717, 722, 723, 724, 725, 726, 727, 728, 729, 730, 731,
    2056, 2060, 2061, 4114, 4115, 4116, 4117, 4118, 4119, 4124, 4125, 4126, 4127
  ]
  WHITE_STEPS = [
    2, 3, 4, 5, 6, 7, 10, 11, 65, 8, 9, 64, 13, 1, 12, 66, 89, 16, 17, 14, 15, 22, 23, 20, 19, 26, 21, 28, 27, 18,
    24, 25, 67, 29, 30, 45, 46, 47, 48, 33, 34, 35, 36, 37, 38, 31, 32, 53, 54, 39, 40, 41, 42, 43, 44, 61, 62, 63,
    0, 68, 69, 59, 60, 49, 50, 51, 52, 55, 56, 57, 58, 70, 71, 73, 72, 86, 87, 88, 90, 74, 75, 76, 77, 78, 79, 80,
    81, 82, 83, 84, 85, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103
  ]
  BLACK = [
    1079, 10, 7, 6, 11, 19, 18, 35, 69, 68, 132, 133, 135, 260, 263, 536, 1047, 1048, 1032, 2151, 2152, 2156, 2103,
    2088, 2071, 2072, 4298, 4299, 4300, 4301, 4200, 4201, 4202, 4203, 4306, 4307, 4308, 4309, 4310, 4311, 4204,
    4205, 4314, 4315, 4180, 4181, 4182, 4183, 4196, 4197, 4178, 4179, 4132, 4151, 4152, 4135, 4136, 4184, 4185,
    4139, 4140, 4186, 4198, 4199, 1039, 4296, 4297, 4187, 4147, 4148, 4149, 8300, 8301, 8266, 8267, 8268, 8269,
    8306, 8307, 8308, 8309, 8310, 8311, 8274, 8275, 8276, 8277, 8282, 8283, 8292, 8293, 2056, 2060, 2061, 4114,
    4115, 4116, 4117, 4118, 4119, 4124, 4125, 4126, 4127
  ]
  BLACK_SORTED = [
    6, 7, 10, 11, 18, 19, 35, 68, 69, 132, 133, 135, 260, 263, 536, 1032, 1039, 1047, 1048, 1079, 2056, 2060, 2061,
    2071, 2072, 2088, 2103, 2151, 2152, 2156, 4114, 4115, 4116, 4117, 4118, 4119, 4124, 4125, 4126, 4127, 4132,
    4135, 4136, 4139, 4140, 4147, 4148, 4149, 4151, 4152, 4178, 4179, 4180, 4181, 4182, 4183, 4184, 4185, 4186,
    4187, 4196, 4197, 4198, 4199, 4200, 4201, 4202, 4203, 4204, 4205, 4296, 4297, 4298, 4299, 4300, 4301, 4306,
    4307, 4308, 4309, 4310, 4311, 4314, 4315, 8266, 8267, 8268, 8269, 8274, 8275, 8276, 8277, 8282, 8283, 8292,
    8293, 8300, 8301, 8306, 8307, 8308, 8309, 8310, 8311
  ]
  BLACK_STEPS = [
    3, 2, 1, 4, 6, 5, 7, 9, 8, 10, 11, 12, 13, 14, 15, 18, 64, 16, 17, 0, 91, 92, 93, 24, 25, 23, 22, 19, 20, 21,
    94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 52, 55, 56, 59, 60, 68, 69, 70, 53, 54, 50, 51, 44, 45, 46, 47, 57,
    58, 61, 67, 48, 49, 62, 63, 30, 31, 32, 33, 40, 41, 65, 66, 26, 27, 28, 29, 34, 35, 36, 37, 38, 39, 42, 43, 73,
    74, 75, 76, 83, 84, 85, 86, 87, 88, 89, 90, 71, 72, 77, 78, 79, 80, 81, 82
  ]

  # +count+ marks.
  #: (Integer) -> String
  def self.marks(count)
    mark = "\0" * 12
    mark.setbyte(11, 1)
    mark * count
  end

  # The bits of +dots+, rows of +width+.
  #: (String, Integer) -> String
  def self.encode(dots, width)
    # a run takes at most 26 bits, and a row ends and begins with one
    out = String.new
    row = "\0" * (width * 13 / 2 + 64)
    size = dots.bytesize
    at = 0
    while at < size
      # the row keeps the mark that it began with
      row.setbyte(11, 1)
      n = 12
      ends = at + width
      black = 0
      while at < ends
        run = 0
        while at < ends && dots.getbyte(at) == black
          run += 1
          at += 1
        end
        if run >= 64
          n = write(row, n, black == 1 ? BLACK[63 + run / 64] : WHITE[63 + run / 64])
          run &= 63
        end
        n = write(row, n, black == 1 ? BLACK[run] : WHITE[run])
        black = 1 - black
      end
      out << row.byteslice(0, n)
    end
    out
  end

  # Writes the bits of +code+ after its 1 to +out+ at +n+ and returns the place after them.
  #: (String, Integer, Integer) -> Integer
  def self.write(out, n, code)
    top = 1
    top <<= 1 while top << 1 <= code
    top >>= 1
    while top > 0
      out.setbyte(n, code & top == 0 ? 0 : 1)
      n += 1
      top >>= 1
    end
    n
  end

  #: (Integer) -> String
  def self.init(width)
    state = "\0" * (ROW + 2 * width)
    put(state, 0, width)
    state
  end

  # Takes +bits+ and returns the new state, then what ended in them: a row as a 1 and its dots, a wrong
  # one as a 0 and the dots of the last good row, and a page as a 2.
  #: (String, String) -> String
  def self.step(state, bits)
    st = state + ""
    width = get(st, 0)
    begun = get(st, 1)
    code = get(st, 2)
    zeros = get(st, 3)
    col = get(st, 4)
    black = get(st, 5)
    more = get(st, 6)
    wrong = get(st, 7)
    empty = get(st, 8)
    seen = get(st, 9)
    out = String.new
    size = bits.bytesize
    i = 0
    while i < size
      bit = bits.getbyte(i)
      i += 1
      if bit == 1 && zeros >= 11
        if begun == 0
          begun = 1
        elsif seen == 0
          # another mark right after one
          empty += 1 if empty < 3
          out << "\2" if empty == 2
        else
          empty = 0
          if wrong == 0 && col == width && more == 0
            j = 0
            while j < width
              st.setbyte(ROW + width + j, st.getbyte(ROW + j))
              j += 1
            end
            out << "\1"
          else
            out << "\0"
          end
          out << st.byteslice(ROW + width, width)
        end
        code = 1
        zeros = 0
        col = 0
        black = 0
        more = 0
        wrong = 0
        seen = 0
        next
      end
      if bit == 1
        zeros = 0
        seen = 1
      elsif zeros < 11
        zeros += 1
      end
      next if begun == 0 || wrong == 1

      if col == width && more == 0
        # only 0s may come before the mark
        wrong = 1 if bit == 1
        next
      end
      # what is no code stays none, and the row then has too few dots
      code = (code << 1) | bit if code < 1 << 13
      run = run_of(code, black)
      if run >= 0
        if col + run > width
          wrong = 1
          next
        end
        j = 0
        while j < run
          st.setbyte(ROW + col + j, black)
          j += 1
        end
        col += run
        more = run >= 64 ? 1 : 0
        black = 1 - black if run < 64
        code = 1
      end
    end
    put(st, 1, begun)
    put(st, 2, code)
    put(st, 3, zeros)
    put(st, 4, col)
    put(st, 5, black)
    put(st, 6, more)
    put(st, 7, wrong)
    put(st, 8, empty)
    put(st, 9, seen)
    st + out
  end

  # The run that +code+ stands for, or -1.
  #: (Integer, Integer) -> Integer
  def self.run_of(code, black)
    low = 0
    high = 103
    while low <= high
      middle = (low + high) >> 1
      key = black == 1 ? BLACK_SORTED[middle] : WHITE_SORTED[middle]
      if key == code
        step = black == 1 ? BLACK_STEPS[middle] : WHITE_STEPS[middle]
        return step < 64 ? step : (step - 63) * 64
      end
      if key < code
        low = middle + 1
      else
        high = middle - 1
      end
    end
    -1
  end

  #: (String, Integer) -> Integer
  def self.get(s, word)
    i = word * 2
    s.getbyte(i) + (s.getbyte(i + 1) << 8)
  end

  #: (String, Integer, Integer) -> void
  def self.put(s, word, v)
    i = word * 2
    s.setbyte(i, v & 255)
    s.setbyte(i + 1, (v >> 8) & 255)
    nil
  end
end
