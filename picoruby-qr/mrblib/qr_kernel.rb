# The computation of picoruby-qr: functions of Integers and Strings only, so spinel-mrbgem can
# compile this file as it is. It follows ISO/IEC 18004 for bytes in the versions 1 to 10.
#
# A square is a String with a byte for each dot: bit 0 is black, and bit 1 that the dot belongs to the
# patterns that every code of the version has and takes no data.
module QRKernel
  # For the levels low, medium, quartile and high, and in each for the versions 1 to 10: the check
  # bytes of a block, and the number of blocks.
  CHECKS = [
    7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26,
    13, 22, 18, 26, 18, 24, 18, 22, 20, 24, 17, 28, 22, 16, 22, 28, 26, 26, 24, 28
  ]
  BLOCKS = [
    1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5,
    1, 1, 2, 2, 4, 4, 6, 6, 8, 8, 1, 1, 2, 4, 4, 4, 5, 6, 8, 8
  ]

  # The bytes that the dots of a version hold, check bytes and all.
  #: (Integer) -> Integer
  def self.room(version)
    dots = (16 * version + 128) * version + 64
    if version >= 2
      marks = version / 7 + 2
      dots -= (25 * marks - 10) * marks - 55
      dots -= 36 if version >= 7
    end
    dots / 8
  end

  # The bytes of data that fit, after 4 bits for their kind and 8 or 16 for their number.
  #: (Integer, Integer) -> Integer
  def self.capacity(version, level)
    at = level * 10 + version - 1
    room(version) - CHECKS[at] * BLOCKS[at] - (version < 10 ? 2 : 3)
  end

  # The square of the code for +bytes+, row by row, 1 for black. +mask+ is one of the 8 patterns that
  # break up even areas, or -1 for the one that suits best.
  #: (String, Integer, Integer, Integer) -> String
  def self.encode(bytes, version, level, mask)
    side = 17 + 4 * version
    square = "\0" * (side * side)
    patterns(square, side, version)
    place(square, side, blocks(data_of(bytes, version, level), version, level))
    if mask < 0
      least = 1 << 30
      i = 0
      while i < 8
        turn(square, side, i)
        write_format(square, side, level, i)
        cost = cost(square, side)
        turn(square, side, i)
        if cost < least
          least = cost
          mask = i
        end
        i += 1
      end
    end
    turn(square, side, mask)
    write_format(square, side, level, mask)
    i = 0
    while i < side * side
      square.setbyte(i, square.getbyte(i) & 1)
      i += 1
    end
    square
  end

  # The bytes that carry +bytes+: their kind and number before them, and what fills the room after.
  #: (String, Integer, Integer) -> String
  def self.data_of(bytes, version, level)
    at = level * 10 + version - 1
    room = room(version) - CHECKS[at] * BLOCKS[at]
    out = "\0" * room
    size = bytes.bytesize
    # all is 4 bits behind, as the kind has 4: 0100 for bytes
    if version < 10
      out.setbyte(0, 0x40 | (size >> 4))
      n = 1
    else
      out.setbyte(0, 0x40 | (size >> 12))
      out.setbyte(1, (size >> 4) & 255)
      n = 2
    end
    left = size & 15
    i = 0
    while i < size
      byte = bytes.getbyte(i)
      out.setbyte(n, (left << 4) | (byte >> 4))
      left = byte & 15
      n += 1
      i += 1
    end
    out.setbyte(n, left << 4)
    n += 1
    fill = 0xEC
    while n < room
      out.setbyte(n, fill)
      fill ^= 0xEC ^ 0x11
      n += 1
    end
    out
  end

  # The product of two elements of the field of 256 elements with the polynomial 0x11D.
  #: (Integer, Integer) -> Integer
  def self.times(a, b)
    product = 0
    while b > 0
      product ^= a if b & 1 == 1
      a <<= 1
      a ^= 0x11D if a > 255
      b >>= 1
    end
    product
  end

  # +data+ in blocks with the check bytes of each, a byte of every block in turn.
  #: (String, Integer, Integer) -> String
  def self.blocks(data, version, level)
    at = level * 10 + version - 1
    checks = CHECKS[at]
    count = BLOCKS[at]
    size = data.bytesize
    # the last +longer+ blocks have a byte more
    short = size / count
    longer = size % count
    out = "\0" * (size + checks * count)

    # the product of x - 2 ** i for i in 0...checks, highest first and without its 1
    divisor = Array.new(checks, 0)
    divisor[checks - 1] = 1
    root = 1
    i = 0
    while i < checks
      j = 0
      while j < checks
        divisor[j] = times(divisor[j], root)
        divisor[j] ^= divisor[j + 1] if j + 1 < checks
        j += 1
      end
      root = times(root, 2)
      i += 1
    end

    rest = Array.new(checks, 0)
    from = 0
    block = 0
    while block < count
      length = short + (block >= count - longer ? 1 : 0)
      i = 0
      while i < checks
        rest[i] = 0
        i += 1
      end
      i = 0
      while i < length
        byte = data.getbyte(from + i)
        # the bytes that only the longer blocks have come after those of all
        out.setbyte(i < short ? i * count + block : short * count + block - (count - longer), byte)
        lead = byte ^ rest[0]
        j = 0
        while j < checks
          rest[j] = (j + 1 < checks ? rest[j + 1] : 0) ^ times(divisor[j], lead)
          j += 1
        end
        i += 1
      end
      i = 0
      while i < checks
        out.setbyte(size + i * count + block, rest[i])
        i += 1
      end
      from += length
      block += 1
    end
    out
  end

  # Draws the patterns of a version, and keeps the places of the format.
  #: (String, Integer, Integer) -> void
  def self.patterns(square, side, version)
    i = 0
    while i < side
      dot(square, side, i, 6, 1 - (i & 1))
      dot(square, side, 6, i, 1 - (i & 1))
      i += 1
    end
    corner(square, side, 3, 3)
    corner(square, side, side - 4, 3)
    corner(square, side, 3, side - 4)
    if version >= 2
      last = 4 * version + 10
      step = version >= 7 ? (last - 6) / 2 : last - 6
      y = 6
      while y <= last
        x = 6
        while x <= last
          # there is none where a corner is
          mark(square, side, x, y) unless (x == 6 && y == 6) || (x == 6 && y == last) || (x == last && y == 6)
          x += step
        end
        y += step
      end
    end
    write_format(square, side, 0, 0)
    return if version < 7

    rest = version
    i = 0
    while i < 12
      rest = (rest << 1) ^ ((rest >> 11) * 0x1F25)
      i += 1
    end
    bits = (version << 12) | rest
    i = 0
    while i < 18
      a = side - 11 + i % 3
      dot(square, side, a, i / 3, (bits >> i) & 1)
      dot(square, side, i / 3, a, (bits >> i) & 1)
      i += 1
    end
  end

  #: (String, Integer, Integer, Integer, Integer) -> void
  def self.dot(square, side, x, y, black)
    square.setbyte(y * side + x, 2 | black)
    nil
  end

  # The larger of the distances of two places in x and in y.
  #: (Integer, Integer) -> Integer
  def self.distance(x, y)
    x = -x if x < 0
    y = -y if y < 0
    x > y ? x : y
  end

  # A square in a corner, around (x, y), with a white line around it.
  #: (String, Integer, Integer, Integer) -> void
  def self.corner(square, side, x, y)
    j = -4
    while j <= 4
      i = -4
      while i <= 4
        if x + i >= 0 && x + i < side && y + j >= 0 && y + j < side
          far = distance(i, j)
          dot(square, side, x + i, y + j, far == 2 || far == 4 ? 0 : 1)
        end
        i += 1
      end
      j += 1
    end
    nil
  end

  # A small square around (x, y).
  #: (String, Integer, Integer, Integer) -> void
  def self.mark(square, side, x, y)
    j = -2
    while j <= 2
      i = -2
      while i <= 2
        dot(square, side, x + i, y + j, distance(i, j) == 1 ? 0 : 1)
        i += 1
      end
      j += 1
    end
    nil
  end

  # Writes the level and the mask at both of their places.
  #: (String, Integer, Integer, Integer) -> void
  def self.write_format(square, side, level, mask)
    bits = format_bits(level, mask)
    i = 0
    while i < 30
      square.setbyte(format_place(side, i), 2 | ((bits >> (i % 15)) & 1))
      i += 1
    end
    dot(square, side, 8, side - 8, 1)
  end

  # The level and the mask in 15 bits, of which 3 may be wrong.
  #: (Integer, Integer) -> Integer
  def self.format_bits(level, mask)
    # low is 1, medium 0, quartile 3 and high 2
    data = ((level ^ 1) << 3) | mask
    rest = data
    i = 0
    while i < 10
      rest = (rest << 1) ^ ((rest >> 9) * 0x537)
      i += 1
    end
    ((data << 10) | rest) ^ 0x5412
  end

  # Where in the square the bit +i+ of the format is: the first 15 at one place, then all again.
  #: (Integer, Integer) -> Integer
  def self.format_place(side, i)
    return i * side + 8 if i < 6
    return (i + 1) * side + 8 if i < 8
    return 8 * side + 7 if i == 8
    return 8 * side + 14 - i if i < 15
    return 8 * side + side + 14 - i if i < 23

    (side - 30 + i) * side + 8
  end

  # Puts the bits of +bytes+ in the free dots: up and down in columns of two, from the right.
  #: (String, Integer, String) -> void
  def self.place(square, side, bytes)
    total = bytes.bytesize * 8
    n = 0
    right = side - 1
    up = true
    while right > 0
      # the column of the row of dots that count
      right = 5 if right == 6
      i = 0
      while i < side
        y = up ? side - 1 - i : i
        x = right
        while x >= right - 1
          at = y * side + x
          if n < total && square.getbyte(at) & 2 == 0
            square.setbyte(at, (bytes.getbyte(n >> 3) >> (7 - (n & 7))) & 1)
            n += 1
          end
          x -= 1
        end
        i += 1
      end
      up = !up
      right -= 2
    end
    nil
  end

  # Turns over the free dots that the pattern +mask+ has.
  #: (String, Integer, Integer) -> void
  def self.turn(square, side, mask)
    y = 0
    while y < side
      x = 0
      while x < side
        at = y * side + x
        v = square.getbyte(at)
        square.setbyte(at, v ^ 1) if v & 2 == 0 && masked?(mask, x, y)
        x += 1
      end
      y += 1
    end
    nil
  end

  #: (Integer, Integer, Integer) -> bool
  def self.masked?(mask, x, y)
    case mask
    when 0 then (x + y) & 1 == 0
    when 1 then y & 1 == 0
    when 2 then x % 3 == 0
    when 3 then (x + y) % 3 == 0
    when 4 then (x / 3 + y / 2) & 1 == 0
    when 5 then x * y % 2 + x * y % 3 == 0
    when 6 then (x * y % 2 + x * y % 3) & 1 == 0
    else ((x + y) % 2 + x * y % 3) & 1 == 0
    end
  end

  # How hard a square is to read: the more, the longer its runs, the larger its even areas, the more
  # it has that looks like a corner, and the further its black is from a half.
  #: (String, Integer) -> Integer
  def self.cost(square, side)
    sum = lines_cost(square, side, side, 1) + lines_cost(square, side, 1, side)
    black = 0
    y = 0
    while y < side
      x = 0
      while x < side
        at = y * side + x
        v = square.getbyte(at) & 1
        black += v
        if x + 1 < side && y + 1 < side && square.getbyte(at + 1) & 1 == v && square.getbyte(at + side) & 1 == v &&
           square.getbyte(at + side + 1) & 1 == v
          sum += 3
        end
        x += 1
      end
      y += 1
    end
    total = side * side
    off = black * 20 - total * 10
    off = -off if off < 0
    sum + (off + total - 1) / total * 10 - 10
  end

  # The part of the cost that comes from rows, or from columns: lines are +line+ bytes apart, and the
  # dots of one +step+.
  #: (String, Integer, Integer, Integer) -> Integer
  def self.lines_cost(square, side, line, step)
    sum = 0
    j = 0
    while j < side
      last = -1
      run = 0
      # the last 11 dots, as if white were before and after
      seen = 0
      i = 0
      while i < side + 4
        v = i < side ? square.getbyte(j * line + i * step) & 1 : 0
        if i < side
          if v == last
            run += 1
            sum += 3 if run == 5
            sum += 1 if run > 5
          else
            last = v
            run = 1
          end
        end
        seen = ((seen << 1) | v) & 0x7FF
        # 1011101 with four white dots on a side
        sum += 40 if seen == 0x5D0 || (i < side && seen == 0x05D)
        i += 1
      end
      j += 1
    end
    sum
  end

  # The bytes in the square +dots+ of +side+, row by row, with a 1 before them. Nothing if too many of
  # the dots are wrong, or if it holds other than bytes.
  #: (String, Integer) -> String
  def self.decode(dots, side)
    format = read_format(dots, side)
    return "" if format < 0

    version = (side - 17) / 4
    data = correct_blocks(take(dots, side, version, format & 7), version, format >> 3)
    data == "" ? "" : bytes_of(data, version)
  end

  # The level times 8 and the mask, from the place that is the closest to one, or -1 if neither is.
  #: (String, Integer) -> Integer
  def self.read_format(dots, side)
    # no two formats are alike in more than 8 bits, so up to 3 wrong ones can be put right
    best = -1
    least = 4
    place = 0
    while place < 30
      bits = 0
      i = 0
      while i < 15
        bits |= (dots.getbyte(format_place(side, place + i)) & 1) << i
        i += 1
      end
      format = 0
      while format < 32
        wrong = bits ^ format_bits(format >> 3, format & 7)
        count = 0
        while wrong > 0
          count += wrong & 1
          wrong >>= 1
        end
        if count < least
          least = count
          best = format
        end
        format += 1
      end
      place += 15
    end
    best
  end

  # The bytes that place put into the free dots, without the mask.
  #: (String, Integer, Integer, Integer) -> String
  def self.take(dots, side, version, mask)
    square = "\0" * (side * side)
    patterns(square, side, version)
    total = room(version) * 8
    out = "\0" * (total / 8)
    n = 0
    right = side - 1
    up = true
    while right > 0
      right = 5 if right == 6
      i = 0
      while i < side
        y = up ? side - 1 - i : i
        x = right
        while x >= right - 1
          at = y * side + x
          if n < total && square.getbyte(at) & 2 == 0
            bit = dots.getbyte(at) & 1
            bit ^= 1 if masked?(mask, x, y)
            out.setbyte(n >> 3, out.getbyte(n >> 3) | (bit << (7 - (n & 7))))
            n += 1
          end
          x -= 1
        end
        i += 1
      end
      up = !up
      right -= 2
    end
    out
  end

  # The data that blocks spread over +bytes+, corrected, or nothing if a block cannot be.
  #: (String, Integer, Integer) -> String
  def self.correct_blocks(bytes, version, level)
    at = level * 10 + version - 1
    checks = CHECKS[at]
    count = BLOCKS[at]
    size = bytes.bytesize - checks * count
    short = size / count
    longer = size % count
    t = tables
    out = "\0" * size
    from = 0
    block = 0
    while block < count
      length = short + (block >= count - longer ? 1 : 0)
      word = "\0" * (length + checks)
      i = 0
      while i < length
        word.setbyte(i, bytes.getbyte(i < short ? i * count + block : short * count + block - (count - longer)))
        i += 1
      end
      i = 0
      while i < checks
        word.setbyte(length + i, bytes.getbyte(size + i * count + block))
        i += 1
      end
      return "" unless correct(word, checks, t)

      i = 0
      while i < length
        out.setbyte(from + i, word.getbyte(i))
        i += 1
      end
      from += length
      block += 1
    end
    out
  end

  # The powers of 2 in the field of times, twice in a row, and after these 510 the logarithm of each
  # element.
  #: () -> Array[Integer]
  def self.tables
    out = Array.new(766, 0)
    x = 1
    i = 0
    while i < 255
      out[i] = x
      out[i + 255] = x
      out[510 + x] = i
      x = times(x, 2)
      i += 1
    end
    out
  end

  # +a+ times 2 to the power of +power+, 0..254.
  #: (Array[Integer], Integer, Integer) -> Integer
  def self.raise_by(t, a, power) = a == 0 ? 0 : t[t[510 + a] + power]

  # Corrects +word+, whose last +checks+ bytes are check bytes, and returns whether that was possible.
  #: (String, Integer, Array[Integer]) -> bool
  def self.correct(word, checks, t)
    sums = Array.new(checks, 0)
    return true if right?(word, checks, t, sums)

    # a polynomial whose roots are the inverses of 2 to the power of each wrong place, counted from the
    # end of the word, by Berlekamp and Massey. The lowest coefficient comes first.
    places = Array.new(checks + 1, 0)
    before = Array.new(checks + 1, 0)
    places[0] = 1
    before[0] = 1
    degree = 0
    round = 0
    while round < checks
      gap = 0
      i = 0
      while i <= round
        gap ^= raise_by(t, places[i], t[510 + sums[round - i]]) if sums[round - i] != 0
        i += 1
      end
      # before times x
      i = checks
      while i > 0
        before[i] = before[i - 1]
        i -= 1
      end
      before[0] = 0
      if gap != 0
        longer = degree * 2 <= round
        power = t[510 + gap]
        i = 0
        while i <= checks
          old = places[i]
          places[i] = old ^ raise_by(t, before[i], power)
          before[i] = raise_by(t, old, (255 - power) % 255) if longer
          i += 1
        end
        degree = round + 1 - degree if longer
      end
      round += 1
    end
    # short codes keep some check bytes to notice what cannot be corrected
    return false if degree > (checks > 10 ? checks / 2 : checks / 2 - 1)

    # the values that are wrong, by Forney
    values = Array.new(checks, 0)
    i = 0
    while i < checks
      j = 0
      while j <= i
        values[i] ^= raise_by(t, sums[i - j], t[510 + places[j]]) if places[j] != 0
        j += 1
      end
      i += 1
    end
    found = 0
    size = word.bytesize
    place = 0
    while place < size
      # the inverse of 2 to the power of the place
      inverse = (256 - size + place) % 255
      sum = 0
      slope = 0
      i = 0
      while i <= degree
        term = raise_by(t, places[i], inverse * i % 255)
        sum ^= term
        slope ^= term if i & 1 == 1
        i += 1
      end
      if sum == 0
        return false if slope == 0

        found += 1
        value = 0
        i = 0
        while i < checks
          value ^= raise_by(t, values[i], inverse * i % 255)
          i += 1
        end
        word.setbyte(place, word.getbyte(place) ^ raise_by(t, value, (255 - t[510 + slope]) % 255))
      end
      place += 1
    end
    # all roots have to be places in the word, and the word right now
    found == degree && right?(word, checks, t, sums)
  end

  # Puts the values of the word at the powers 0, 1... of 2 into +sums+ and returns whether all are 0.
  #: (String, Integer, Array[Integer], Array[Integer]) -> bool
  def self.right?(word, checks, t, sums)
    right = true
    size = word.bytesize
    i = 0
    while i < checks
      sum = 0
      place = 0
      while place < size
        sum = raise_by(t, sum, i) ^ word.getbyte(place)
        place += 1
      end
      sums[i] = sum
      right = false if sum != 0
      i += 1
    end
    right
  end

  # What data_of put into +data+, after a 1, also if it is in several parts. Nothing for other kinds.
  #: (String, Integer) -> String
  def self.bytes_of(data, version)
    total = data.bytesize * 8
    long = version < 10 ? 8 : 16
    out = "\0" * (data.bytesize + 1)
    out.setbyte(0, 1)
    n = 1
    at = 0
    while at + 4 <= total
      kind = bits_at(data, at, 4)
      at += 4
      break if kind == 0
      return "" if kind != 4 || at + long > total

      size = bits_at(data, at, long)
      at += long
      return "" if at + size * 8 > total

      while size > 0
        out.setbyte(n, bits_at(data, at, 8))
        n += 1
        at += 8
        size -= 1
      end
    end
    out.byteslice(0, n)
  end

  # The +count+ bits from the bit +at+ on.
  #: (String, Integer, Integer) -> Integer
  def self.bits_at(data, at, count)
    v = 0
    while count > 0
      v = (v << 1) | ((data.getbyte(at >> 3) >> (7 - (at & 7))) & 1)
      at += 1
      count -= 1
    end
    v
  end
end
