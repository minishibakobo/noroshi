module Ish
  class Encoder
    # The bytes of a line without its check value.
    FORMS = { jis7: 61, jis8: 67, sjis: 71 }

    # +name+ is what the file is called, without directories and spaces. +form+ is :jis7, of 7-bit
    # characters, or :jis8 or :sjis, which are shorter and only for text in Shift_JIS. With the +size+
    # of the file its data may come in pieces.
    def initialize(name:, form: :jis7, size: nil)
      raise ArgumentError, "name must have 1..200 bytes" if name.bytesize < 1 || name.bytesize > 200

      name.each_byte do |byte|
        # controls, a space, / : and \
        raise ArgumentError, "name must have no space, /, : or \\" if byte <= 32 || byte == 47 || byte == 58 || byte == 92
      end
      raise ArgumentError, "form must be :jis7, :jis8 or :sjis" unless FORMS[form]
      raise ArgumentError, "size must be 0...2**30" if size && (size < 0 || size >= 1 << 30)

      @name = name
      @bytes = FORMS[form]
      @size = size
      @left = nil
      @kept = ""
      @check = 0
    end

    # The lines of text that hold +data+: a whole file, or the next piece of one if its size is known.
    # Then it returns the lines of the blocks that are full, and the last ones with the last byte.
    def encode(data)
      size = @size || data.bytesize
      raise ArgumentError, "data has 2**30 bytes or more" if size >= 1 << 30
      raise ArgumentError, "data beyond the size of the file" if data.bytesize > (@left || size)

      out = ""
      unless @left
        out << IshKernel.head(@name, size, @bytes)
        @left = size
        @check = 0xFFFF
      end
      @left -= data.bytesize
      @check = IshKernel.crc(@check, data, 0, data.bytesize)
      @kept << data
      if @left == 0
        # the end is the check value, with all bits turned
        ending = "\0" * 2
        ending.setbyte(0, (@check >> 8) ^ 255)
        ending.setbyte(1, (@check & 255) ^ 255)
        @kept << ending
        @left = nil
        full = @kept.bytesize
      else
        block = (@bytes - 1) * (@bytes - 1)
        full = @kept.bytesize / block * block
      end
      out << IshKernel.blocks(@kept.byteslice(0, full), @bytes)
      @kept = @kept.byteslice(full, @kept.bytesize)
      out
    end
  end

  # Reads one file. What it returns before complete? is true may still turn out to be wrong.
  class Decoder
    def initialize
      @state = IshKernel.init
    end

    # Takes the next +text+, cut anywhere, and returns the data of the blocks that ended in it. Lines
    # that are not of the file are passed over.
    def decode(text)
      take(IshKernel.step(@state, text))
    end

    # Says that no more text comes, and returns the data of the block that has not ended.
    def finish
      take(IshKernel.finish(@state))
    end

    # The name of the file without directories, or nil before its first line.
    def name
      IshKernel.phase(@state) == 0 ? nil : IshKernel.file_name(@state)
    end

    # The bytes of the file, or nil before its first line.
    def size
      IshKernel.phase(@state) == 0 ? nil : IshKernel.file_size(@state)
    end

    # Whether the whole file was read and its check value is right.
    def complete?
      IshKernel.phase(@state) == 2
    end

    # Whether the file cannot be read: more lines were lost than the others can make up for, its
    # check value is wrong, or it is of another kind.
    def failed?
      IshKernel.phase(@state) == 3
    end

    private

    def take(out)
      size = @state.bytesize
      @state = out.byteslice(0, size)
      out.byteslice(size, out.bytesize - size)
    end
  end
end
