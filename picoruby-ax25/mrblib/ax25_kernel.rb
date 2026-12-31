# The computation of picoruby-ax25: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is. Addresses are text with a space between two: the destination, the
# source and the repeaters.
#
# In a frame an address is 6 characters filled up with spaces, each shifted left by 1, and a byte with
# the bits CRRSSSSE: C tells a command from a response, or that a repeater has sent the frame on, R
# are 1, S is the SSID, and E is 1 in the last address. A control byte of 3 is a UI frame, and a
# protocol byte of 0xF0 no protocol above.
module AX25Kernel
  # Whether +text+ is 1 to 6 capitals and digits, with a - and 1 to 15 after them or not.
  #: (String) -> bool
  def self.address?(text)
    size = text.bytesize
    i = 0
    i += 1 while i < size && letter?(text.getbyte(i))
    return false if i == 0 || i > 6
    return true if i == size
    return false if text.getbyte(i) != 45 || size > i + 3 || size < i + 2

    first = text.getbyte(i + 1) - 48
    return first >= 1 && first <= 9 if size == i + 2

    second = text.getbyte(i + 2) - 48
    first == 1 && second >= 0 && second <= 5
  end

  # Whether +byte+ is a capital or a digit.
  #: (Integer) -> bool
  def self.letter?(byte) = (byte >= 65 && byte <= 90) || (byte >= 48 && byte <= 57)

  #: (String, String) -> String
  def self.encode(addresses, info)
    size = addresses.bytesize
    out = String.new
    count = 0
    i = 0
    while i < size
      address = "\x40" * 7
      n = 0
      while i < size && letter?(addresses.getbyte(i))
        address.setbyte(n, addresses.getbyte(i) << 1)
        n += 1
        i += 1
      end
      ssid = 0
      if i < size && addresses.getbyte(i) == 45
        i += 1
        while i < size && addresses.getbyte(i) != 32
          ssid = ssid * 10 + addresses.getbyte(i) - 48
          i += 1
        end
      end
      # the space
      i += 1
      # a command has the C of its destination set
      address.setbyte(6, (count == 0 ? 0xE0 : 0x60) | (ssid << 1) | (i > size ? 1 : 0))
      out << address
      count += 1
    end
    out << "\x03\xF0" << info
    out
  end

  # The addresses of +frame+, with a * after a repeater that has sent it on, or nothing if it is no UI
  # frame.
  #: (String) -> String
  def self.header(frame)
    count = addresses_in(frame)
    return "" if count == 0

    # the poll bit is no part of the kind
    return "" if frame.getbyte(count * 7) & 0xEF != 3 || frame.getbyte(count * 7 + 1) != 0xF0

    text = String.new
    i = 0
    while i < count
      n = 0
      while n < 6 && frame.getbyte(i * 7 + n) != 0x40
        letter = "\0" * 1
        letter.setbyte(0, frame.getbyte(i * 7 + n) >> 1)
        text << letter
        n += 1
      end
      last = frame.getbyte(i * 7 + 6)
      ssid = (last >> 1) & 15
      text << "-" << ssid.to_s if ssid > 0
      text << "*" if i > 1 && last > 127
      i += 1
      text << " " if i < count
    end
    text
  end

  # What a UI +frame+ holds.
  #: (String) -> String
  def self.info(frame)
    at = addresses_in(frame) * 7 + 2
    frame.byteslice(at, frame.bytesize - at)
  end

  # The number of addresses that +frame+ begins with, or 0 if they are not right or no 2 bytes follow.
  #: (String) -> Integer
  def self.addresses_in(frame)
    size = frame.bytesize
    count = 0
    while count < 10 && size >= count * 7 + 9
      n = 0
      ended = false
      while n < 6
        byte = frame.getbyte(count * 7 + n)
        if byte == 0x40
          ended = true
        elsif ended || byte & 1 == 1 || !letter?(byte >> 1)
          return 0
        end
        n += 1
      end
      return 0 if frame.getbyte(count * 7) == 0x40

      count += 1
      return count < 2 ? 0 : count if frame.getbyte(count * 7 - 1) & 1 == 1
    end
    0
  end
end
