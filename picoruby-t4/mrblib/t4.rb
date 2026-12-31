module T4
  # Raises ArgumentError unless a row can have +width+ dots.
  # @private
  def self.check(width)
    raise ArgumentError, "width must be 1..2560" if width < 1 || width > 2560
  end

  class Encoder
    # A row has +width+ dots. A fax has 1728.
    def initialize(width:)
      T4.check(width)
      @width = width
    end

    # The bits of the next rows of +dots+, one byte for each, 1 for black. Each row begins with a mark.
    def encode(dots)
      raise ArgumentError, "dots must be whole rows of #{@width}" if dots.bytesize % @width != 0

      T4Kernel.encode(dots, @width)
    end

    # The bits that end a page: six marks.
    def finish
      T4Kernel.marks(6)
    end
  end

  class Decoder
    # The rows that did not arrive right. Each was given as a copy of the one before.
    attr_reader :damaged

    def initialize(width:)
      T4.check(width)
      @width = width
      @state = T4Kernel.init(width)
      @damaged = 0
      @finished = false
    end

    # Takes the next +bits+, cut anywhere, and returns the rows that ended in them.
    def decode(bits)
      out = T4Kernel.step(@state, bits)
      at = @state.bytesize
      @state = out.byteslice(0, at)
      rows = []
      while at < out.bytesize
        kind = out.getbyte(at)
        at += 1
        if kind == 2
          @finished = true
        else
          @finished = false
          @damaged += 1 if kind == 0
          rows << out.byteslice(at, @width)
          at += @width
        end
      end
      rows
    end

    # Whether the page has ended and no other has begun.
    def finished?
      @finished
    end
  end
end
