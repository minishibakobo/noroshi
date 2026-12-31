# The computation of picoruby-reed_solomon: functions of Integers and Strings only, so spinel-mrbgem
# can compile this file as it is.
#
# A word is a polynomial over the field of 256 elements, whose first byte is the highest coefficient
# and whose roots are the powers +first_root+, +first_root+ + 1... of 2. Polynomials in Arrays have
# the lowest coefficient first.
module ReedSolomonKernel
  # The powers of 2 in the field of +polynomial+, twice in a row, and after these 510 the logarithm
  # of each element.
  #: (Integer) -> Array[Integer]
  def self.tables(polynomial)
    out = Array.new(766, 0)
    x = 1
    i = 0
    while i < 255
      out[i] = x
      out[i + 255] = x
      out[510 + x] = i
      x <<= 1
      x ^= polynomial if x > 255
      i += 1
    end
    out
  end

  #: (Array[Integer], Integer, Integer) -> Integer
  def self.times(t, a, b) = a == 0 || b == 0 ? 0 : t[t[510 + a] + t[510 + b]]

  # +a+ divided by +b+, which is not 0.
  #: (Array[Integer], Integer, Integer) -> Integer
  def self.over(t, a, b) = a == 0 ? 0 : t[t[510 + a] + 255 - t[510 + b]]

  #: (String, Integer, Integer, Integer, Integer) -> String
  def self.encode(bytes, data, check, polynomial, first_root)
    t = tables(polynomial)
    # the product of x - root for all roots, without its highest coefficient, which is 1
    roots = Array.new(check + 1, 0)
    roots[0] = 1
    i = 0
    while i < check
      root = t[(first_root + i) % 255]
      j = i + 1
      while j > 0
        roots[j] = roots[j - 1] ^ times(t, roots[j], root)
        j -= 1
      end
      roots[0] = times(t, roots[0], root)
      i += 1
    end

    size = bytes.bytesize / data
    out = bytes + "\0" * (size * check)
    rest = Array.new(check, 0)
    column = 0
    while column < size
      i = 0
      while i < check
        rest[i] = 0
        i += 1
      end
      # what is left of the word divided by that product
      part = 0
      while part < data
        lead = bytes.getbyte(part * size + column) ^ rest[check - 1]
        i = check - 1
        while i > 0
          rest[i] = rest[i - 1] ^ times(t, lead, roots[i])
          i -= 1
        end
        rest[0] = times(t, lead, roots[0])
        part += 1
      end
      i = 0
      while i < check
        out.setbyte((data + i) * size + column, rest[check - 1 - i])
        i += 1
      end
      column += 1
    end
    out
  end

  # +bytes+ with all words corrected, or nothing if one cannot be. The bytes at which +marks+ has a 1
  # are known to be wrong.
  #: (String, String, Integer, Integer, Integer, Integer) -> String
  def self.decode(bytes, marks, data, check, polynomial, first_root)
    t = tables(polynomial)
    parts = data + check
    size = bytes.bytesize / parts
    out = bytes + ""
    column = 0
    while column < size
      return "" unless correct(out, marks, column, size, parts, check, first_root, t)

      column += 1
    end
    out
  end

  # Corrects the word at +column+ and returns whether that was possible.
  #: (String, String, Integer, Integer, Integer, Integer, Integer, Array[Integer]) -> bool
  def self.correct(out, marks, column, size, parts, check, first_root, t)
    sums = Array.new(check, 0)
    return true if values_at_roots(out, column, size, parts, check, first_root, t, sums)

    # a polynomial whose roots are the inverses of 2 to the power of each wrong place, counted from the
    # end of the word: first of those known
    places = Array.new(check + 1, 0)
    places[0] = 1
    known = 0
    part = 0
    while part < parts
      if marks.getbyte(part * size + column) == 1
        return false if known == check

        known += 1
        j = known
        while j > 0
          places[j] ^= times(t, places[j - 1], t[parts - 1 - part])
          j -= 1
        end
      end
      part += 1
    end

    # then of the others, by Berlekamp and Massey
    before = Array.new(check + 1, 0)
    i = 0
    while i <= check
      before[i] = places[i]
      i += 1
    end
    degree = known
    round = known
    while round < check
      gap = 0
      i = 0
      while i <= round
        gap ^= times(t, places[i], sums[round - i])
        i += 1
      end
      # before times x
      i = check
      while i > 0
        before[i] = before[i - 1]
        i -= 1
      end
      before[0] = 0
      if gap != 0
        longer = degree * 2 <= round + known
        i = 0
        while i <= check
          old = places[i]
          places[i] = old ^ times(t, gap, before[i])
          before[i] = over(t, old, gap) if longer
          i += 1
        end
        degree = round + 1 + known - degree if longer
      end
      round += 1
    end
    return false if degree * 2 - known > check

    # the values that are wrong, by Forney
    values = Array.new(check, 0)
    i = 0
    while i < check
      j = 0
      while j <= i
        values[i] ^= times(t, sums[i - j], places[j])
        j += 1
      end
      i += 1
    end
    found = 0
    part = 0
    while part < parts
      # the inverse of 2 to the power of the place
      inverse = (255 - (parts - 1 - part)) % 255
      sum = 0
      slope = 0
      i = 0
      while i <= check
        term = times(t, places[i], t[inverse * i % 255])
        sum ^= term
        slope ^= term if i & 1 == 1
        i += 1
      end
      if sum == 0
        return false if slope == 0

        found += 1
        value = 0
        i = 0
        while i < check
          value ^= times(t, values[i], t[inverse * i % 255])
          i += 1
        end
        # slope has a factor of the inverse too much
        value = times(t, over(t, value, slope), t[inverse * first_root % 255])
        place = part * size + column
        out.setbyte(place, out.getbyte(place) ^ value)
      end
      part += 1
    end
    # all roots have to be places in the word, and the word right now
    found == degree && values_at_roots(out, column, size, parts, check, first_root, t, sums)
  end

  # Puts the values of the word at +column+ at the roots into +sums+ and returns whether all are 0.
  #: (String, Integer, Integer, Integer, Integer, Integer, Array[Integer], Array[Integer]) -> bool
  def self.values_at_roots(out, column, size, parts, check, first_root, t, sums)
    right = true
    i = 0
    while i < check
      root = t[(first_root + i) % 255]
      sum = 0
      part = 0
      while part < parts
        sum = times(t, sum, root) ^ out.getbyte(part * size + column)
        part += 1
      end
      sums[i] = sum
      right = false if sum != 0
      i += 1
    end
    right
  end
end
