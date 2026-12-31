# The computation of picoruby-zmodem: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is.
#
# On the line a header is * and ZDLE, a letter for its form, a kind, 4 bytes and a check value. B is
# in hexadecimal, A in binary with a CRC of 16 bits and C one of 32. Data follows some headers in
# pieces: bytes, ZDLE with a letter for what comes next, and a check value over both. In binary, ZDLE
# and what a line may take for itself are sent as ZDLE and the byte with bit 6 turned over.
#
# A reader's state is a String of 8221 bytes. The numbers are little-endian:
#   0-3    0 between headers, 1 after a *, 2 after its ZDLE, 3 in a hexadecimal header, 4 in a binary
#          one, 5 in data, 6 in the check value of data, 7 between a hexadecimal header and its data
#   4-7    1 if check values have 32 bits
#   8-11   1 after a ZDLE
#   12-15  ZDLEs in a row
#   16-19  bytes kept
#   20-23  bytes of the data that a letter has ended
#   24-    those bytes
#
# What it reads comes as tokens. A header is H, its kind and its 4 bytes, data is D, its letter, its
# size in 4 bytes and its bytes, a wrong check value is E, and five ZDLEs in a row, which end all, C.
module ZmodemKernel
  STATE_SIZE = 8221
  KEPT = 24

  # The most bytes of data in a piece.
  LARGEST = 8192

  # The CRC of 16 bits over the +size+ bytes at +at+, after +crc+.
  #: (Integer, String, Integer, Integer) -> Integer
  def self.crc16(crc, bytes, at, size)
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

  # The CRC of 32 bits over the +size+ bytes at +at+, as 4 bytes. It is computed as two halves, to
  # keep the numbers small.
  #: (String, Integer, Integer) -> String
  def self.crc32(bytes, at, size)
    high = 0xFFFF
    low = 0xFFFF
    i = at
    while i < at + size
      low ^= bytes.getbyte(i)
      j = 0
      while j < 8
        odd = low & 1
        low = (low >> 1) | ((high & 1) << 15)
        high >>= 1
        if odd == 1
          low ^= 0x8320
          high ^= 0xEDB8
        end
        j += 1
      end
      i += 1
    end
    out = "\0" * 4
    out.setbyte(0, (low & 255) ^ 255)
    out.setbyte(1, (low >> 8) ^ 255)
    out.setbyte(2, (high & 255) ^ 255)
    out.setbyte(3, (high >> 8) ^ 255)
    out
  end

  # The check value of the first +size+ bytes of +bytes+.
  #: (String, Integer, bool) -> String
  def self.check(bytes, size, wide)
    return crc32(bytes, 0, size) if wide

    crc = crc16(0, bytes, 0, size)
    out = "\0" * 2
    out.setbyte(0, crc >> 8)
    out.setbyte(1, crc & 255)
    out
  end

  # A header in hexadecimal: its +kind+ and the 4 bytes of +position+, the lowest first.
  #: (Integer, Integer) -> String
  def self.hex_header(kind, position)
    raw = raw_header(kind, position)
    raw << check(raw, 5, false)
    out = String.new
    out << "**\x18B"
    i = 0
    while i < 7
      digits = "\0" * 2
      digits.setbyte(0, digit(raw.getbyte(i) >> 4))
      digits.setbyte(1, digit(raw.getbyte(i) & 15))
      out << digits
      i += 1
    end
    out << "\r\x8A"
    # XON, but for ZACK and ZFIN
    out << "\x11" if kind != 3 && kind != 8
    out
  end

  #: (Integer) -> Integer
  def self.digit(value) = value < 10 ? 48 + value : 87 + value

  # A binary header.
  #: (Integer, Integer, bool, bool) -> String
  def self.header(kind, position, wide, all)
    raw = raw_header(kind, position)
    raw << check(raw, 5, wide)
    out = String.new
    out << (wide ? "*\x18C" : "*\x18A") << escape(raw, all)
    out
  end

  #: (Integer, Integer) -> String
  def self.raw_header(kind, position)
    raw = "\0" * 5
    raw.setbyte(0, kind)
    raw.setbyte(1, position & 255)
    raw.setbyte(2, (position >> 8) & 255)
    raw.setbyte(3, (position >> 16) & 255)
    raw.setbyte(4, (position >> 24) & 255)
    raw
  end

  # A piece of data that ends with +letter+.
  #: (String, Integer, bool, bool) -> String
  def self.data(bytes, letter, wide, all)
    size = bytes.bytesize
    raw = bytes + "\0"
    raw.setbyte(size, letter)
    ending = "\x18\0" + ""
    ending.setbyte(1, letter)
    escape(bytes, all) + ending + escape(check(raw, size + 1, wide), all)
  end

  # +bytes+ with a ZDLE before each that a line may take for itself, or before +all+ controls.
  #: (String, bool) -> String
  def self.escape(bytes, all)
    size = bytes.bytesize
    out = "\0" * (size * 2)
    n = 0
    i = 0
    while i < size
      byte = bytes.getbyte(i)
      low = byte & 127
      # ZDLE, DLE, XON, XOFF and CR
      if byte == 24 || low == 16 || low == 17 || low == 19 || low == 13 || (all && low < 32)
        out.setbyte(n, 24)
        n += 1
        byte ^= 64
      end
      out.setbyte(n, byte)
      n += 1
      i += 1
    end
    out.byteslice(0, n)
  end

  #: () -> String
  def self.init = "\0" * STATE_SIZE

  # Takes +input+ and returns the new state, then the tokens read.
  #: (String, String) -> String
  def self.step(state, input)
    st = state.byteslice(0, STATE_SIZE)
    phase = get(st, 0)
    wide = get(st, 4) == 1
    escaped = get(st, 8) == 1
    row = get(st, 12)
    kept = get(st, 16)
    length = get(st, 20)
    out = String.new
    size = input.bytesize
    i = 0
    while i < size
      byte = input.getbyte(i)
      i += 1
      row = byte == 24 ? row + 1 : 0
      if row == 5
        out << "C"
        phase = 0
        escaped = false
        next
      end

      if phase < 3
        if byte == 42
          phase = 1
        elsif phase == 1 && byte == 24
          phase = 2
        elsif phase == 2 && byte >= 65 && byte <= 67
          phase = byte == 66 ? 3 : 4
          wide = byte == 67
          escaped = false
          kept = 0
        else
          phase = 0
        end
        next
      end

      if phase == 3
        v = number(byte)
        if v < 0
          out << "E"
          phase = 0
          next
        end
        st.setbyte(KEPT + kept / 2, kept & 1 == 0 ? v << 4 : st.getbyte(KEPT + kept / 2) | v)
        kept += 1
        if kept == 14
          token = header_token(st, false)
          out << token
          # data begins after the end of the line
          phase = data_after?(token, st) ? 7 : 0
          wide = false
          kept = 0
        end
        next
      end

      if phase == 7
        phase = 5 if byte & 127 == 10
        next
      end

      if escaped && byte == 24
        # they come together only to end all
        next
      elsif !escaped
        # XON and XOFF are the line's own
        next if byte & 127 == 17 || byte & 127 == 19
        if byte == 24
          escaped = true
          next
        end
      else
        escaped = false
        if phase == 5 && byte >= 104 && byte <= 107
          length = kept
          st.setbyte(KEPT + kept, byte)
          kept += 1
          phase = 6
          next
        end
        if byte == 108
          byte = 127
        elsif byte == 109
          byte = 255
        elsif byte & 96 == 64
          byte ^= 64
        else
          out << "E"
          phase = 0
          next
        end
      end

      if phase == 5 && kept == LARGEST
        out << "E"
        phase = 0
        next
      end
      st.setbyte(KEPT + kept, byte)
      kept += 1
      if phase == 4 && kept == (wide ? 9 : 7)
        token = header_token(st, wide)
        out << token
        phase = data_after?(token, st) ? 5 : 0
        kept = 0
      elsif phase == 6 && kept == length + (wide ? 5 : 3)
        letter = st.getbyte(KEPT + length)
        if right?(st, length + 1, wide)
          head = "\0" * 6
          head.setbyte(0, 68)
          head.setbyte(1, letter)
          put(head, 2, length)
          out << head << st.byteslice(KEPT, length)
          # after i and j more data follows, after h and k a header
          phase = letter == 105 || letter == 106 ? 5 : 0
        else
          out << "E"
          phase = 0
        end
        kept = 0
      end
    end
    put(st, 0, phase)
    put(st, 4, wide ? 1 : 0)
    put(st, 8, escaped ? 1 : 0)
    put(st, 12, row)
    put(st, 16, kept)
    put(st, 20, length)
    st + out
  end

  # Whether data follows the header kept in +st+, of which +token+ was made: ZSINIT, ZFILE, ZDATA and
  # ZCOMMAND have some.
  #: (String, String) -> bool
  def self.data_after?(token, st)
    kind = st.getbyte(KEPT)
    token != "E" && (kind == 2 || kind == 4 || kind == 10 || kind == 18)
  end

  # The token of the header kept in +st+.
  #: (String, bool) -> String
  def self.header_token(st, wide)
    right?(st, 5, wide) ? "H" + st.byteslice(KEPT, 5) : "E"
  end

  # Whether the first +size+ bytes kept are followed by their check value.
  #: (String, Integer, bool) -> bool
  def self.right?(st, size, wide)
    check(st.byteslice(KEPT, size), size, wide) == st.byteslice(KEPT + size, wide ? 4 : 2)
  end

  # The value of a hexadecimal digit, or -1. Bit 7 does not count.
  #: (Integer) -> Integer
  def self.number(byte)
    byte &= 127
    return byte - 48 if byte >= 48 && byte <= 57

    byte >= 97 && byte <= 102 ? byte - 87 : -1
  end

  # The integer of 4 bytes at +i+ of +s+.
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
