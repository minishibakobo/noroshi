# The computation of picoruby-hdlc: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is.
#
# A decoder's state is a String of 21 + max_size + 2 bytes. The numbers are little-endian:
#   0     1 between an opening flag and the end of its frame, else 0
#   1     1s in a row so far, 7 for more
#   2     the byte being filled
#   3     1 if a wrong bit is to be put right
#   4     0
#   5-8   bits taken since the flag
#   9-12  the size of the largest message
#   13-16 frames dropped
#   17-20 frames put right
#   21-   the bytes taken since the flag
module HDLCKernel
  BYTES = 21

  #: (String, Integer) -> Integer
  def self.crc(bytes, size)
    c = 0xFFFF
    i = 0
    while i < size
      c ^= bytes.getbyte(i)
      j = 0
      while j < 8
        c = (c & 1) == 1 ? (c >> 1) ^ 0x8408 : c >> 1
        j += 1
      end
      i += 1
    end
    c ^ 0xFFFF
  end

  #: (String, Integer, Integer) -> String
  def self.encode(message, head, tail)
    size = message.bytesize
    check = crc(message, size)
    out = "\0" * ((head + tail) * 8 + (size + 2) * 8 + (size + 2) * 8 / 5)
    n = 0
    i = 0
    while i < head
      n = flag(out, n)
      i += 1
    end
    ones = 0
    i = 0
    while i < size + 2
      v = i < size ? message.getbyte(i) : (i == size ? check & 255 : check >> 8)
      j = 0
      while j < 8
        if (v >> j) & 1 == 1
          out.setbyte(n, 1)
          ones += 1
        else
          ones = 0
        end
        n += 1
        if ones == 5
          n += 1
          ones = 0
        end
        j += 1
      end
      i += 1
    end
    i = 0
    while i < tail
      n = flag(out, n)
      i += 1
    end
    out.byteslice(0, n)
  end

  # Writes 01111110 at +n+ of +out+, which holds 0s there, and returns the index after it.
  #: (String, Integer) -> Integer
  def self.flag(out, n)
    i = 1
    while i < 7
      out.setbyte(n + i, 1)
      i += 1
    end
    n + 8
  end

  #: (Integer, bool) -> String
  def self.init(max_size, repair)
    state = "\0" * (BYTES + max_size + 2)
    put(state, 9, max_size)
    state.setbyte(3, 1) if repair
    state
  end

  # Takes +bits+ and returns the new state, then each message that ended as its size in 4 bytes and
  # its bytes.
  #: (String, String) -> String
  def self.step(state, bits)
    st = state.byteslice(0, state.bytesize)
    sync = st.getbyte(0)
    ones = st.getbyte(1)
    cur = st.getbyte(2)
    n = get(st, 5)
    limit = get(st, 9) + 2
    dropped = get(st, 13)
    messages = ""
    size = bits.bytesize
    i = 0
    while i < size
      if bits.getbyte(i) == 1
        ones += 1 if ones < 7
        if ones == 7
          dropped += 1 if sync == 1 && n > 7
          sync = 0
        end
        bit = 1
      elsif ones == 6
        # n is 7 when the flag follows another, or 6 when the two share a 0
        if sync == 1 && n > 7
          length = (n >> 3) - 2
          if n & 7 == 7 && length > 0 && (crc_ok?(st, length) || mend?(st, length))
            head = "\0" * 4
            put(head, 0, length)
            messages = messages + head + st.byteslice(BYTES, length)
          else
            dropped += 1
          end
        end
        sync = 1
        ones = 0
        cur = 0
        n = 0
        bit = -1
      else
        bit = ones == 5 ? -1 : 0
        ones = 0
      end
      if sync == 1 && bit >= 0
        cur |= bit << (n & 7)
        n += 1
        if n & 7 == 0
          if (n >> 3) > limit
            dropped += 1
            sync = 0
          else
            st.setbyte(BYTES - 1 + (n >> 3), cur)
          end
          cur = 0
        end
      end
      i += 1
    end
    st.setbyte(0, sync)
    st.setbyte(1, ones)
    st.setbyte(2, cur)
    put(st, 5, n)
    put(st, 13, dropped)
    st + messages
  end

  #: (String) -> Integer
  def self.dropped(state) = get(state, 13)

  #: (String) -> Integer
  def self.repaired(state) = get(state, 17)

  #: (String, Integer) -> Integer
  def self.size_at(out, i) = get(out, i)

  # Whether the message of +length+ bytes in +st+ is followed by its check value.
  #: (String, Integer) -> bool
  def self.crc_ok?(st, length) = difference(st, length) == 0

  # The bits in which the check value of the message of +length+ bytes and the one after it differ.
  #: (String, Integer) -> Integer
  def self.difference(st, length)
    crc(st.byteslice(BYTES, length), length) ^ (st.getbyte(BYTES + length) + (st.getbyte(BYTES + 1 + length) << 8))
  end

  # Turns the one bit of the message of +length+ bytes that makes it right, if there is one and it is
  # wanted, and returns whether it is right now.
  #: (String, Integer) -> bool
  def self.mend?(st, length)
    return false if st.getbyte(3) == 0

    wrong = difference(st, length)
    # one bit of the check value itself
    found = wrong & (wrong - 1) == 0
    # what a wrong bit changes in the check value, from the last one back
    change = 0x8408
    i = length * 8 - 1
    while !found && i >= 0
      if change == wrong
        place = BYTES + (i >> 3)
        st.setbyte(place, st.getbyte(place) ^ (1 << (i & 7)))
        found = true
      end
      change = (change & 1) == 1 ? (change >> 1) ^ 0x8408 : change >> 1
      i -= 1
    end
    put(st, 17, get(st, 17) + 1) if found
    found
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
