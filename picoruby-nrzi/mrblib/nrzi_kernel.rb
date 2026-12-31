# The computation of picoruby-nrzi: functions of Strings only, so spinel-mrbgem can compile this
# file as it is. The state of both directions is the last level, a String of one byte.
module NRZIKernel
  #: (String, String) -> String
  def self.encode(level, bits)
    size = bits.bytesize
    out = "\0" * size
    now = level.getbyte(0)
    i = 0
    while i < size
      now = 1 - now if bits.getbyte(i) == 0
      out.setbyte(i, now)
      i += 1
    end
    out
  end

  #: (String, String) -> String
  def self.decode(level, levels)
    size = levels.bytesize
    out = "\0" * size
    last = level.getbyte(0)
    i = 0
    while i < size
      now = levels.getbyte(i)
      out.setbyte(i, 1) if now == last
      last = now
      i += 1
    end
    out
  end
end
