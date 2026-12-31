# The computation of picoruby-ish: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is. Written after goish by winebarrel, https://github.com/winebarrel/goish,
# which is in the public domain by CC0 1.0. These are its formats jis7, jis8 and sjis.
#
# A line has +l+ + 2 bytes: its number in the block, l - 1 of data and a check value. l is 61 in jis7,
# where a line is 78 characters, 67 in jis8 with 79, and 71 in sjis with 78. A block has up to l - 1
# lines of data, numbered from 1, and two of sums: l makes the sum of each column 0, and l + 2 the sum
# of each diagonal, which goes 1 column to the right with each line and from the last one to the
# first. Lines at the end that a block does not need count as if they had their number and 0s. The
# file is followed by its check value, and preceded by a line in jis7 that describes it.
#
# A decoder's state is a String of 5937 bytes. The numbers are little-endian:
#   0-3     0 before the first line, 1 in the file, 2 after it, 3 if it cannot be read
#   4-7     bytes of the file
#   8-11    bytes given out, the check value included
#   12-15   the check value of those
#   16-19   the last line of this block, or 0
#   20-23   characters of the line that has not ended
#   24-27   bytes of the name
#   28-31   l
#   32-     those characters, up to 256
#   288-    the name, up to 256 bytes
#   544-    the first line, 63 bytes
#   607-    1 for each line of this block that has come, 0 to 73
#   681-    those lines, l bytes each
#   5935-   the check value of the last line of the block before
module IshKernel
  STATE_SIZE = 5937
  LINE = 32
  NAME = 288
  FIRST = 544
  COME = 607
  ROWS = 681
  LAST = 5935

  # The characters of jis8 for 0 to 127, with 46 in the place of 63 so that they go up. Those above
  # 160 are Japanese ones of half width, in a byte each.
  EIGHT = [
    35, 37, 38, 39, 41, 43, 44, 46, 47, 50, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 65, 66, 67, 68, 69, 70, 71, 72,
    73, 75, 76, 78, 79, 82, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106,
    107, 108, 109, 110, 112, 113, 114, 115, 116, 117, 118, 120, 121, 122, 124, 161, 162, 163, 164, 165, 166, 167, 168,
    169, 170, 171, 172, 174, 175, 176, 177, 178, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 192, 193, 194,
    195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 206, 207, 208, 209, 210, 212, 213, 214, 215, 216, 217, 218, 219,
    220, 221, 222
  ]

  # The characters of a line.
  #: (Integer) -> Integer
  def self.width(l) = l == 67 ? 79 : 78

  # The characters of jis7 for 0 to 90 are 33 to 126 without #, . and `.
  #: (Integer) -> Integer
  def self.character(value)
    c = value + 33
    c += 1 if c >= 35
    c += 1 if c >= 46
    c += 1 if c >= 96
    c
  end

  # The value of the character +c+, or -1.
  #: (Integer) -> Integer
  def self.value(c)
    return -1 if c < 33 || c > 126 || c == 35 || c == 46 || c == 96

    v = c - 33
    v -= 1 if c > 35
    v -= 1 if c > 46
    v -= 1 if c > 96
    v
  end

  # The value of the character +c+ of jis8, or -1.
  #: (Integer) -> Integer
  def self.eight(c)
    return -1 if c == 46

    c = 46 if c == 63
    low = 0
    high = 127
    while low <= high
      middle = (low + high) >> 1
      return middle if EIGHT[middle] == c

      if EIGHT[middle] < c
        low = middle + 1
      else
        high = middle - 1
      end
    end
    -1
  end

  # The character of sjis for +v+ of 0 to 181. After one that is the first half of a character of two
  # bytes in Shift_JIS, +second+, it is one that can be the other half, and else one that is none.
  #: (Integer, bool) -> Integer
  def self.kanji(v, second)
    c = v + 64
    c += 1 if c >= 96
    c += 1 if c >= 127
    c += 1 if c >= 160
    return c if second

    # these are such halves in some writing or other
    return c - 89 if c >= 128 && c <= 136
    return 48 if c == 152

    c >= 234 ? c - 185 : c
  end

  # The value of the character +c+ of sjis, or -1.
  #: (Integer, bool) -> Integer
  def self.kanji_value(c, second)
    unless second
      if c >= 39 && c <= 47
        c += 89
      elsif c == 48
        c = 152
      elsif c >= 49 && c <= 63
        c += 185
      elsif (c >= 128 && c <= 136) || c == 152 || c >= 234
        return -1
      end
    end
    return -1 if c < 64 || c > 248 || c == 96 || c == 127 || c == 160

    v = c - 64
    v -= 1 if c > 96
    v -= 1 if c > 127
    v -= 1 if c > 160
    v
  end

  # Whether +c+ is the first half of a character of two bytes in Shift_JIS.
  #: (Integer) -> bool
  def self.half?(c) = (c >= 128 && c <= 159) || (c >= 224 && c <= 252)

  # The CRC-16 of the polynomial 0x1021 over the +size+ bytes at +at+, after +crc+.
  #: (Integer, String, Integer, Integer) -> Integer
  def self.crc(crc, bytes, at, size)
    i = at
    while i < at + size
      crc ^= bytes.getbyte(i) << 8
      j = 0
      while j < 8
        crc = crc & 0x8000 == 0 ? crc << 1 : ((crc << 1) ^ 0x1021) & 0xFFFF
        j += 1
      end
      i += 1
    end
    crc
  end

  # Writes the check value of the first +size+ bytes of +line+ after them.
  #: (String, Integer) -> void
  def self.seal(line, size)
    check = crc(0xFFFF, line, 0, size) ^ 0xFFFF
    line.setbyte(size, check >> 8)
    line.setbyte(size + 1, check & 255)
    nil
  end

  # The bytes of +line+ as characters and a line feed. The lowest bit is the first.
  #: (String, Integer) -> String
  def self.write_line(line, l)
    return write_seven(line) if l == 61

    out = "\n" * (width(l) + 1)
    n = 0
    have = 0
    bits = 0
    second = false
    i = 0
    while i < l + 2
      have |= line.getbyte(i) << bits
      bits += 8
      i += 1
      if l == 67
        # 7 bits as a character, and 6 are left for the last one
        while bits >= 7 || (i == 69 && bits > 0)
          c = EIGHT[have & 127]
          out.setbyte(n, c == 46 ? 63 : c)
          n += 1
          have >>= 7
          bits -= 7
        end
      elsif i == 1
        # 7 bits as one of jis8
        c = EIGHT[have & 127]
        out.setbyte(0, c == 46 ? 63 : c)
        n = 1
        have >>= 7
        bits = 1
      elsif bits >= 15
        # 15 bits as two
        v = have & 32_767
        c = kanji(v / 182, second)
        out.setbyte(n, c)
        second = !second && half?(c)
        c = kanji(v % 182, second)
        out.setbyte(n + 1, c)
        second = !second && half?(c)
        n += 2
        have >>= 15
        bits -= 15
      end
    end
    if l == 71
      # the last 7 bits, with no half at the end
      c = kanji(have, second)
      c += 64 if !second && half?(c)
      out.setbyte(n, c)
    end
    out
  end

  # The 63 bytes of +line+ in jis7: 24 bits as 4 characters, and then 13 bits as 2 each.
  #: (String) -> String
  def self.write_seven(line)
    out = "\n" * 79
    n = 0
    have = 0
    bits = 0
    i = 0
    while i < 63
      have |= line.getbyte(i) << bits
      bits += 8
      i += 1
      if i <= 3
        while bits >= 6
          out.setbyte(n, character(have & 63))
          n += 1
          have >>= 6
          bits -= 6
        end
      elsif bits >= 13 || i == 63
        v = have & 8191
        out.setbyte(n, character(v / 91))
        out.setbyte(n + 1, character(v % 91))
        n += 2
        have >>= 13
        bits -= 13
      end
    end
    out
  end

  # The l + 2 bytes of the characters at +at+ of +text+, or nothing if they are no line.
  #: (String, Integer, Integer) -> String
  def self.read_line(text, at, l)
    line = "\0" * (l + 2)
    count = width(l)
    n = 0
    have = 0
    bits = 0
    second = false
    i = 0
    while i < count
      c = text.getbyte(at + i)
      i += 1
      if l == 61 && i > 4
        v = value(c)
        low = value(text.getbyte(at + i))
        i += 1
        v = v < 0 || low < 0 ? -1 : v * 91 + low
        most = 8191
        size = 13
      elsif l == 61
        v = value(c)
        most = 63
        size = 6
      elsif l == 67 || i == 1
        v = eight(c)
        most = 127
        size = 7
      elsif i == count
        c -= 64 if !second && c >= 201 && c <= 223
        v = kanji_value(c, second)
        most = 127
        size = 7
      else
        v = kanji_value(c, second)
        second = !second && half?(c)
        c = text.getbyte(at + i)
        i += 1
        low = kanji_value(c, second)
        second = !second && half?(c)
        v = v < 0 || low < 0 ? -1 : v * 182 + low
        most = 32_767
        size = 15
      end
      return "" if v < 0 || v > most

      have |= v << bits
      bits += size
      while bits >= 8
        line.setbyte(n, have & 255) if n < l + 2
        n += 1
        have >>= 8
        bits -= 8
      end
    end
    # a value and its check value have this one
    crc(0xFFFF, line, 0, l + 2) == 0x1D0F ? line : ""
  end

  # The line that describes a file: its size, the form of its lines, and its name as 8 and 3
  # characters.
  #: (String, Integer, Integer) -> String
  def self.first_line(name, size, l)
    line = "\0" * 63
    put(line, 2, size)
    line.setbyte(6, l + 2)
    line.setbyte(8, l + 1)
    line.setbyte(10, l == 67 ? 8 : 16)
    line.setbyte(11, bits_of(l))
    length = name.bytesize
    dot = length - 1
    dot -= 1 while dot >= 0 && name.getbyte(dot) != 46
    dot = length if dot < 0
    i = 0
    while i < 11
      from = i < 8 ? i : dot + 1 + i - 8
      ends = i < 8 ? dot : length
      line.setbyte(12 + i, from < ends ? name.getbyte(from) : 32)
      i += 1
    end
    line.setbyte(25, 1)
    seal(line, 61)
    line
  end

  # The bits by which a first line names the format.
  #: (Integer) -> Integer
  def self.bits_of(l) = l == 61 ? 13 : (l == 67 ? 8 : 15)

  # The lines before those of a file: a comment, and three times what describes it.
  #: (String, Integer, Integer) -> String
  def self.head(name, size, l)
    lines = (size + l) / (l - 1)
    out = String.new
    out << "<<< " << name << " " << size.to_s << " byte (" << (l == 61 ? "jis7" : (l == 67 ? "jis8" : "sjis")) << ") ["
    out << (lines + (lines + l - 2) / (l - 1) * 2 + 4).to_s << " lines] picoruby-ish >>>\n"
    first = write_line(first_line(name, size, l), 61)
    out << first << first << first
  end

  # The lines for +data+, which is whole blocks of (l - 1) ** 2 bytes, or the end of a file with its
  # check value.
  #: (String, Integer) -> String
  def self.blocks(data, l)
    size = data.bytesize
    out = String.new
    at = 0
    while at < size
      block = empty_block(l)
      row = 1
      while row < l && at < size
        c = 1
        while c < l && at < size
          block.setbyte(row * l + c, data.getbyte(at))
          at += 1
          c += 1
        end
        out << sealed(block, row, l)
        row += 1
      end
      sums = missing_sums(block, 0, l, 0, l)
      c = 1
      while c < l
        block.setbyte(l * l + c, sums.getbyte(c))
        c += 1
      end
      out << sealed(block, l, l)
      sums = missing_sums(block, 0, 0, 0, l)
      c = 1
      while c < l
        block.setbyte((l + 2) * l + c, sums.getbyte(l + (c + l - 2) % l))
        c += 1
      end
      out << sealed(block, l + 2, l)
    end
    out
  end

  # Lines of l bytes that hold their number and 0s.
  #: (Integer) -> String
  def self.empty_block(l)
    block = "\0" * ((l + 3) * l)
    row = 0
    while row < l + 3
      block.setbyte(row * l, row)
      row += 1
    end
    block
  end

  # The line +row+ of +block+ as text.
  #: (String, Integer, Integer) -> String
  def self.sealed(block, row, l)
    line = block.byteslice(row * l, l) + "\0\0"
    seal(line, l)
    write_line(line, l)
  end

  # What the lines +a+ and +b+ of the block at +at+ of +s+ have to add for all sums to be 0: l bytes
  # for the columns and l for the diagonals, without the line of the sums of these.
  #: (String, Integer, Integer, Integer, Integer) -> String
  def self.missing_sums(s, at, a, b, l)
    out = "\0" * (2 * l)
    row = 1
    while row <= l
      if row != a && row != b
        c = 0
        while c < l
          byte = s.getbyte(at + row * l + c)
          d = l + (c - row + l) % l
          out.setbyte(c, (out.getbyte(c) - byte) & 255)
          out.setbyte(d, (out.getbyte(d) - byte) & 255)
          c += 1
        end
      end
      row += 1
    end
    out
  end

  #: () -> String
  def self.init
    state = "\0" * STATE_SIZE
    put(state, 12, 0xFFFF)
    state
  end

  # Takes +text+ and returns the new state, then the data read.
  #: (String, String) -> String
  def self.step(state, text)
    st = state.byteslice(0, STATE_SIZE)
    out = String.new
    length = get(st, 20)
    size = text.bytesize
    i = 0
    while i < size
      byte = text.getbyte(i)
      i += 1
      if byte == 10 || byte == 13
        out << take_line(st, length) if length > 0
        length = 0
      elsif length < 256
        st.setbyte(LINE + length, byte)
        length += 1
      end
    end
    put(st, 20, length)
    st + out
  end

  # Ends the text and returns the new state, then the data of the last block.
  #: (String) -> String
  def self.finish(state)
    st = state.byteslice(0, STATE_SIZE)
    length = get(st, 20)
    out = String.new
    out << take_line(st, length) if length > 0
    put(st, 20, 0)
    if get(st, 0) == 1
      out << end_block(st) if get(st, 16) > 0
      put(st, 0, 3) if get(st, 0) == 1
    end
    st + out
  end

  #: (String) -> String
  def self.file_name(state) = state.byteslice(NAME, get(state, 24))

  #: (String) -> Integer
  def self.file_size(state) = get(state, 4)

  #: (String) -> Integer
  def self.phase(state) = get(state, 0)

  # Takes the line of +length+ characters that +st+ holds and returns the data of a block that ends
  # with it.
  #: (String, Integer) -> String
  def self.take_line(st, length)
    # what mail adds to the end
    length -= 1 while length > 0 && (st.getbyte(LINE + length - 1) == 32 || st.getbyte(LINE + length - 1) == 9)
    phase = get(st, 0)
    return "" if phase > 1

    if phase == 0
      line = length == 78 ? read_line(st, LINE, 61) : ""
      if line == ""
        long_name(st, length)
      elsif line.getbyte(0) == 0
        begin_file(st, line)
      end
      return ""
    end

    l = get(st, 28)
    line = length == width(l) ? read_line(st, LINE, l) : ""
    # the first line of a file is in jis7 always
    line = read_line(st, LINE, 61) if line == "" && l != 61 && length == 78
    return "" if line == ""

    row = line.getbyte(0)
    return "" if row > 0 && line.bytesize != l + 2

    out = String.new
    if row == 0
      return "" if line == st.byteslice(FIRST, 63)

      # another file begins
      out << end_block(st) if get(st, 16) > 0
      put(st, 0, 3) if get(st, 0) == 1
      return out
    end
    return "" if row == l + 1 || row > l + 2
    # the last line of the block before, once more
    return "" if row == l + 2 && line.byteslice(l, 2) == st.byteslice(LAST, 2)

    # a smaller number begins the next block
    out << end_block(st) if row < get(st, 16)
    return out if get(st, 0) != 1

    c = 0
    while c < l
      st.setbyte(ROWS + row * l + c, line.getbyte(c))
      c += 1
    end
    st.setbyte(COME + row, 1)
    put(st, 16, row)
    if row == l + 2
      st.setbyte(LAST, line.getbyte(l))
      st.setbyte(LAST + 1, line.getbyte(l + 1))
    end
    out << end_block(st) if row == l + 2 || last_block_whole?(st)
    out
  end

  # Keeps the name of a line like <<< name ... >>>, without directories.
  #: (String, Integer) -> void
  def self.long_name(st, length)
    return nil if length < 5 || st.byteslice(LINE, 4) != "<<< "

    from = 4
    ends = 4
    while ends < length && st.getbyte(LINE + ends) != 32
      byte = st.getbyte(LINE + ends)
      ends += 1
      from = ends if byte == 47 || byte == 58 || byte == 92
    end
    i = from
    while i < ends
      st.setbyte(NAME + i - from, st.getbyte(LINE + i))
      i += 1
    end
    put(st, 24, ends - from)
    nil
  end

  # Begins the file that +line+ describes.
  #: (String, String) -> void
  def self.begin_file(st, line)
    i = 0
    while i < 63
      st.setbyte(FIRST + i, line.getbyte(i))
      i += 1
    end
    short = String.new
    i = 0
    while i < 11
      short << "." if i == 8 && line.getbyte(20) != 32
      byte = line.getbyte(12 + i)
      if byte == 32
        # the rest of these 8 or 3
        i = i < 8 ? 7 : 10
      elsif byte == 47 || byte == 58 || byte == 92
        short = String.new
      else
        short << line.byteslice(12 + i, 1)
      end
      i += 1
    end
    unless long_for?(file_name(st), short)
      i = 0
      while i < short.bytesize
        st.setbyte(NAME + i, short.getbyte(i))
        i += 1
      end
      put(st, 24, short.bytesize)
    end

    # one volume of lines of a form that is known, and a size that a number here can hold
    l = line.getbyte(6) - 2
    right = (l == 61 || l == 67 || l == 71) && line.getbyte(1) == 0 && line.getbyte(7) == 0 && line.getbyte(11) == bits_of(l) &&
            line.getbyte(5) < 64
    put(st, 28, right ? l : 61)
    put(st, 4, right ? get(line, 2) : 0)
    put(st, 0, right ? 1 : 3)
    clear_block(st)
    nil
  end

  # Whether +long+ is the name that +short+ was cut from.
  #: (String, String) -> bool
  def self.long_for?(long, short)
    i = 0
    i += 1 while i < 8 && i < long.bytesize && i < short.bytesize && long.getbyte(i) == short.getbyte(i)
    i < long.bytesize && (i == 8 || i == short.bytesize || short.getbyte(i) == 46)
  end

  #: (String) -> void
  def self.clear_block(st)
    i = COME
    while i < LAST
      st.setbyte(i, 0)
      i += 1
    end
    l = get(st, 28)
    row = 1
    while row < l + 3
      st.setbyte(ROWS + row * l, row)
      row += 1
    end
    put(st, 16, 0)
    nil
  end

  # The lines of data that this block has.
  #: (String) -> Integer
  def self.rows_here(st)
    l = get(st, 28)
    rows = (get(st, 4) - get(st, 8) + l) / (l - 1)
    rows > l - 1 ? l - 1 : rows
  end

  # Whether nothing but sums can come after the lines of this block that have come.
  #: (String) -> bool
  def self.last_block_whole?(st)
    most = get(st, 28) - 1
    return false if get(st, 4) + 2 - get(st, 8) > most * most

    row = rows_here(st)
    row -= 1 while row > 0 && st.getbyte(COME + row) == 1
    row == 0
  end

  # Ends the block: makes up for its lost lines and returns its data. The file cannot be read if too
  # many are lost.
  #: (String) -> String
  def self.end_block(st)
    rows = rows_here(st)
    unless recover(st, rows)
      put(st, 0, 3)
      return ""
    end
    l = get(st, 28)
    size = get(st, 4)
    done = get(st, 8)
    check = get(st, 12)
    out = String.new
    row = 1
    while row <= rows
      left = size + 2 - done
      left = l - 1 if left > l - 1
      check = crc(check, st, ROWS + row * l + 1, left)
      data = size - done
      data = l - 1 if data > l - 1
      out << st.byteslice(ROWS + row * l + 1, data) if data > 0
      done += left
      row += 1
    end
    put(st, 8, done)
    put(st, 12, check)
    # the check value of a file and its own check value is this one
    put(st, 0, check == 0x1D0F ? 2 : 3) if done == size + 2
    clear_block(st)
    out
  end

  # Fills in the lost ones of the first +rows+ lines. Returns whether that is possible.
  #: (String, Integer) -> bool
  def self.recover(st, rows)
    l = get(st, 28)
    a = 0
    b = 0
    lost = 0
    row = 1
    while row <= l
      if st.getbyte(COME + row) == 0 && (row <= rows || (row == l && lost > 0))
        lost += 1
        a = b
        b = row
      end
      row += 1
    end
    return true if lost == 0
    return false if lost > 2 || (lost == 2 && st.getbyte(COME + l + 2) == 0)

    sums = missing_sums(st, ROWS, a, b, l)
    if lost == 1
      c = 1
      while c < l
        st.setbyte(ROWS + b * l + c, sums.getbyte(c))
        c += 1
      end
      return true
    end

    # The first diagonal sum is not sent. It is what makes all of them the sum of the line numbers.
    first = -(l * (l + 1) / 2)
    c = 1
    while c < l
      first -= st.getbyte(ROWS + (l + 2) * l + c)
      c += 1
    end
    # Of a, column 0 is known. It gives a byte of b on the same diagonal, that one a byte of a in the
    # same column, and so on through all columns, as l is a prime.
    c = b - a
    known = a
    while c != 0
      d = (c - b + l) % l
      sum = d == l - 2 ? first : st.getbyte(ROWS + (l + 2) * l + (d + 2) % l)
      byte = (sums.getbyte(l + d) - sum - known) & 255
      known = (sums.getbyte(c) - byte) & 255
      st.setbyte(ROWS + b * l + c, byte)
      st.setbyte(ROWS + a * l + c, known)
      c = (c + b - a) % l
    end
    true
  end

  #: (String, Integer) -> Integer
  def self.get(s, i)
    s.getbyte(i) + (s.getbyte(i + 1) << 8) + (s.getbyte(i + 2) << 16) + (s.getbyte(i + 3) << 24)
  end

  #: (String, Integer, Integer) -> void
  def self.put(s, i, v)
    s.setbyte(i, v & 255)
    s.setbyte(i + 1, (v >> 8) & 255)
    s.setbyte(i + 2, (v >> 16) & 255)
    s.setbyte(i + 3, (v >> 24) & 255)
    nil
  end
end
