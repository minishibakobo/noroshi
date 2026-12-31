module ConvolutionalCode
  # Raises ArgumentError unless the computation can hold these settings.
  # @private
  def self.check(constraint, polynomials)
    raise ArgumentError, "constraint must be 3..7" if constraint < 3 || constraint > 7
    raise ArgumentError, "polynomials must be 2" if polynomials.size != 2
    polynomials.each do |polynomial|
      raise ArgumentError, "a polynomial must have 1 to #{constraint} bits" if polynomial < 1 || polynomial >= 1 << constraint
    end
  end

  class Encoder
    # Each bit sent depends on the last +constraint+ bits, those that a polynomial has a 1 for. The
    # highest bit of a polynomial stands for the newest one.
    def initialize(constraint: 7, polynomials: [0o171, 0o133])
      ConvolutionalCode.check(constraint, polynomials)

      @constraint = constraint
      @polynomials = polynomials
    end

    # Two bits for each of +bits+ and for the 0s that end them, one less than the constraint.
    def encode(bits)
      ConvolutionalCodeKernel.encode(bits, @constraint, @polynomials[0], @polynomials[1])
    end
  end

  class Decoder
    # Passes over the first +skip+ bits, 0 or 1. A receiver that does not know which bit is the first
    # of two needs a decoder of either kind.
    def initialize(constraint: 7, polynomials: [0o171, 0o133], skip: 0)
      ConvolutionalCode.check(constraint, polynomials)
      raise ArgumentError, "skip must be 0 or 1" if skip != 0 && skip != 1

      @state = ConvolutionalCodeKernel.init(constraint, polynomials[0], polynomials[1], skip)
    end

    # Takes the next +bits+, cut anywhere, and returns the most likely bits that were encoded, up to
    # 96 behind.
    def decode(bits)
      take(ConvolutionalCodeKernel.step(@state, bits))
    end

    # Returns the bits that decode still holds back, and begins anew.
    def finish
      take(ConvolutionalCodeKernel.finish(@state))
    end

    private

    def take(out)
      size = @state.bytesize
      @state = out.byteslice(0, size)
      out.byteslice(size, out.bytesize - size)
    end
  end
end
