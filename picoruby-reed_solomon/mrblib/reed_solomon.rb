module ReedSolomon
  # Raises ArgumentError unless the computation can hold these settings.
  # @private
  def self.check(data, check, polynomial, first_root)
    raise ArgumentError, "data and check must be 1 or more, and 255 or less together" if data < 1 || check < 1 || data + check > 255
    raise ArgumentError, "polynomial must be 256..511" if polynomial < 256 || polynomial > 511
    raise ArgumentError, "first_root must be 0..254" if first_root < 0 || first_root > 254
  end

  class Encoder
    # Bytes are cut into +data+ parts of one size, and +check+ parts more are made of them. The bytes
    # at the same place of all parts are a word of the code. +polynomial+ makes the field, and
    # +first_root+ is the first power of 2 that is a root of the words.
    def initialize(data:, check:, polynomial: 0x11D, first_root: 1)
      ReedSolomon.check(data, check, polynomial, first_root)

      @data = data
      @check = check
      @polynomial = polynomial
      @first_root = first_root
    end

    # +bytes+, a multiple of the number of data parts, and the check parts after them.
    def encode(bytes)
      raise ArgumentError, "bytes must be a multiple of #{@data}" if bytes.bytesize % @data != 0

      ReedSolomonKernel.encode(bytes, @data, @check, @polynomial, @first_root)
    end
  end

  class Decoder
    def initialize(data:, check:, polynomial: 0x11D, first_root: 1)
      ReedSolomon.check(data, check, polynomial, first_root)

      @data = data
      @check = check
      @polynomial = polynomial
      @first_root = first_root
    end

    # The bytes that were encoded, or nil if +bytes+ has more errors than can be corrected. +lost+ are
    # the places in +bytes+ that are known to be wrong. In each word as many of them can be made up for
    # as there are check parts, and half as many wrong ones at unknown places.
    def decode(bytes, lost = [])
      parts = @data + @check
      raise ArgumentError, "bytes must be a multiple of #{parts}" if bytes.bytesize % parts != 0

      marks = "\0" * bytes.bytesize
      lost.each do |place|
        raise ArgumentError, "no place #{place}" if place < 0 || place >= bytes.bytesize

        marks.setbyte(place, 1)
      end
      out = ReedSolomonKernel.decode(bytes, marks, @data, @check, @polynomial, @first_root)
      out.bytesize == bytes.bytesize ? out.byteslice(0, bytes.bytesize / parts * @data) : nil
    end
  end
end
