module OOK
  # Raises ArgumentError unless the computation can hold this setting.
  # @private
  def self.check(baud)
    raise ArgumentError, "baud must be 1..100000" if baud < 1 || baud > 100_000
  end

  class Modulator
    def initialize(baud:)
      OOK.check(baud)

      @baud = baud
    end

    # +bits+ as light: 1 is on and 0 is off, and equal bits in a row are one time.
    def modulate(bits)
      OOKKernel.modulate(bits, @baud)
    end
  end

  class Demodulator
    # Reads up to +max_run+ equal bits in a row. Light that stays longer is no signal.
    def initialize(baud:, max_run: 2100)
      OOK.check(baud)
      raise ArgumentError, "max_run must be 1 or more" if max_run < 1

      @state = OOKKernel.init(baud, max_run)
    end

    # Takes the next +blinks+, cut anywhere, and returns the bits read from them.
    def demodulate(blinks)
      out = OOKKernel.step(@state, blinks)
      size = @state.bytesize
      @state = out.byteslice(0, size)
      out.byteslice(size, out.bytesize - size)
    end
  end
end
