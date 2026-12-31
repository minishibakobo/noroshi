module NRZI
  class Encoder
    def initialize
      @level = "\1"
    end

    # The levels for +bits+: a 0 changes the level and a 1 keeps it. The next bits go on from the
    # last level.
    def encode(bits)
      levels = NRZIKernel.encode(@level, bits)
      @level = levels.byteslice(levels.bytesize - 1, 1) if levels.bytesize > 0
      levels
    end
  end

  class Decoder
    def initialize
      @level = "\1"
    end

    # Takes the next +levels+, cut anywhere, and returns their bits.
    def decode(levels)
      bits = NRZIKernel.decode(@level, levels)
      @level = levels.byteslice(levels.bytesize - 1, 1) if levels.bytesize > 0
      bits
    end
  end
end
