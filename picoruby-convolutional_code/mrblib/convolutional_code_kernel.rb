# The computation of picoruby-convolutional_code: functions of Integers and Strings only, so
# spinel-mrbgem can compile this file as it is.
#
# The encoder is a register of the last bits, the newest the highest. Without its lowest bit it is one
# of up to 64 states. A decoder keeps for each state how many bits have to be wrong for the encoder to
# be there now, and for each of the last bits from which of two states it came. Once these are 96, it
# goes back from the best state to the first of them: the ways from all states have met by then, and
# the first 56 bits are sure.
#
# A decoder's state is a String of 840 bytes:
#   0      the constraint
#   1-2    the polynomials
#   3      the bits to pass over at the start
#   4      bits still to pass over
#   5      1 if the first bit of two is kept
#   6      that bit
#   7      how many of the last 96 bits are kept
#   8-71   for each state the bits wrong, less those of the best one
#   72-839 for each of 96 bits 8 bytes, with a bit for each state
module ConvolutionalCodeKernel
  STATE_SIZE = 840
  WRONG = 8
  WAYS = 72
  LENGTH = 96
  SURE = 56

  # The two bits that the register +register+ sends, as 0 to 3.
  #: (Integer, Integer, Integer) -> Integer
  def self.output(register, first, second) = parity(register & first) * 2 + parity(register & second)

  #: (Integer) -> Integer
  def self.parity(value)
    value ^= value >> 4
    value ^= value >> 2
    (value ^ (value >> 1)) & 1
  end

  #: (String, Integer, Integer, Integer) -> String
  def self.encode(bits, constraint, first, second)
    size = bits.bytesize + constraint - 1
    out = "\0" * (size * 2)
    register = 0
    i = 0
    while i < size
      bit = i < bits.bytesize ? bits.getbyte(i) : 0
      register = (register >> 1) | (bit << (constraint - 1))
      sent = output(register, first, second)
      out.setbyte(i * 2, sent >> 1)
      out.setbyte(i * 2 + 1, sent & 1)
      i += 1
    end
    out
  end

  #: (Integer, Integer, Integer, Integer) -> String
  def self.init(constraint, first, second, skip)
    state = "\0" * STATE_SIZE
    state.setbyte(0, constraint)
    state.setbyte(1, first)
    state.setbyte(2, second)
    state.setbyte(3, skip)
    state.setbyte(4, skip)
    state
  end

  # Takes +bits+ and returns the new state, then the bits decoded.
  #: (String, String) -> String
  def self.step(state, bits)
    st = state.byteslice(0, STATE_SIZE)
    constraint = st.getbyte(0)
    states = 1 << (constraint - 1)
    skip = st.getbyte(4)
    half = st.getbyte(5)
    kept = st.getbyte(6)
    count = st.getbyte(7)
    # what each register sends
    sends = Array.new(states * 2, 0)
    i = 0
    while i < states * 2
      sends[i] = output(i, st.getbyte(1), st.getbyte(2))
      i += 1
    end
    wrong = Array.new(states, 0)
    i = 0
    while i < states
      wrong[i] = st.getbyte(WRONG + i)
      i += 1
    end
    out = String.new

    at = 0
    size = bits.bytesize
    while at < size
      bit = bits.getbyte(at)
      at += 1
      if skip > 0
        skip -= 1
        next
      end
      if half == 0
        half = 1
        kept = bit
        next
      end
      half = 0
      came = kept * 2 + bit

      now = Array.new(states, 0)
      best = 255
      i = 0
      while i < states
        # the two registers that lead to the state i differ in their lowest bit
        a = differ(sends[i * 2], came) + wrong[(i * 2) & (states - 1)]
        b = differ(sends[i * 2 + 1], came) + wrong[(i * 2 + 1) & (states - 1)]
        place = WAYS + count * 8 + (i >> 3)
        ways = st.getbyte(place) & (255 ^ (1 << (i & 7)))
        if b < a
          ways |= 1 << (i & 7)
          a = b
        end
        st.setbyte(place, ways)
        now[i] = a
        best = a if a < best
        i += 1
      end
      i = 0
      while i < states
        wrong[i] = now[i] - best
        i += 1
      end
      count += 1
      next if count < LENGTH

      out << way_back(st, states, best_state(wrong, states), count, SURE)
      i = WAYS
      while i < WAYS + (LENGTH - SURE) * 8
        st.setbyte(i, st.getbyte(i + SURE * 8))
        i += 1
      end
      count -= SURE
    end

    st.setbyte(4, skip)
    st.setbyte(5, half)
    st.setbyte(6, kept)
    st.setbyte(7, count)
    i = 0
    while i < states
      st.setbyte(WRONG + i, wrong[i])
      i += 1
    end
    st + out
  end

  # Returns a state as at the start, then the bits that are held back.
  #: (String) -> String
  def self.finish(state)
    states = 1 << (state.getbyte(0) - 1)
    wrong = Array.new(states, 0)
    i = 0
    while i < states
      wrong[i] = state.getbyte(WRONG + i)
      i += 1
    end
    count = state.getbyte(7)
    out = way_back(state, states, best_state(wrong, states), count, count)
    fresh = "\0" * STATE_SIZE
    i = 0
    while i < 4
      fresh.setbyte(i, state.getbyte(i))
      i += 1
    end
    fresh.setbyte(4, state.getbyte(3))
    fresh + out
  end

  # The number of bits in which two of 0 to 3 differ.
  #: (Integer, Integer) -> Integer
  def self.differ(a, b)
    c = a ^ b
    (c >> 1) + (c & 1)
  end

  #: (Array[Integer], Integer) -> Integer
  def self.best_state(wrong, states)
    best = 0
    i = 1
    while i < states
      best = i if wrong[i] < wrong[best]
      i += 1
    end
    best
  end

  # The first +wanted+ of the +count+ bits that led to the state +now+.
  #: (String, Integer, Integer, Integer, Integer) -> String
  def self.way_back(st, states, now, count, wanted)
    out = "\0" * wanted
    i = count - 1
    while i >= 0
      # the newest bit is the highest of the state
      out.setbyte(i, now * 2 / states) if i < wanted
      way = (st.getbyte(WAYS + i * 8 + (now >> 3)) >> (now & 7)) & 1
      now = (now * 2 + way) & (states - 1)
      i -= 1
    end
    out
  end
end
