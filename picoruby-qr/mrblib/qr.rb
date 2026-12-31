module QR
  class Encoder
    LEVELS = [:low, :medium, :quartile, :high]

    # The dots of a side, with the margin.
    attr_reader :side
    # The most bytes that fit.
    attr_reader :capacity

    # +version+ is the size: 17 + 4 * version dots a side. +correction+ is how much of the dots may be
    # wrong: :low 7%, :medium 15%, :quartile 25% or :high 30%. +margin+ is of white dots around.
    def initialize(version:, correction: :medium, margin: 4)
      raise ArgumentError, "version must be 1..10" if version < 1 || version > 10

      level = LEVELS.index(correction)
      raise ArgumentError, "correction must be :low, :medium, :quartile or :high" unless level
      raise ArgumentError, "margin must be 0..100" if margin < 0 || margin > 100

      @version = version
      @level = level
      @margin = margin
      @side = 17 + 4 * version + 2 * margin
      @capacity = QRKernel.capacity(version, level)
    end

    # The dots of a code for +bytes+, row by row: one byte for each, 1 for black.
    def encode(bytes)
      raise ArgumentError, "#{bytes.bytesize} bytes do not fit, #{@capacity} do" if bytes.bytesize > @capacity

      dots = QRKernel.encode(bytes, @version, @level, -1)
      inner = @side - 2 * @margin
      edge = "\0" * @margin
      blank = "\0" * (@side * @margin)
      out = String.new
      out << blank
      row = 0
      while row < inner
        out << edge << dots.byteslice(row * inner, inner) << edge
        row += 1
      end
      out << blank
    end
  end

  class Decoder
    # +margin+ is of the white dots around.
    def initialize(margin: 4)
      raise ArgumentError, "margin must be 0..100" if margin < 0 || margin > 100

      @margin = margin
    end

    # The bytes of the code that +dots+ show, row by row as Encoder#encode returns them. nil if they are
    # no code of the versions 1 to 10, if too many of them are wrong, or if the code holds a kind that
    # Encoder does not write.
    def decode(dots)
      side = 0
      side += 1 while side * side < dots.bytesize
      inner = side - 2 * @margin
      return nil if side * side != dots.bytesize || inner < 21 || inner > 57 || inner % 4 != 1

      square = String.new
      row = 0
      while row < inner
        square << dots.byteslice((row + @margin) * side + @margin, inner)
        row += 1
      end
      read = QRKernel.decode(square, inner)
      read == "" ? nil : read.byteslice(1, read.bytesize - 1)
    end
  end
end
