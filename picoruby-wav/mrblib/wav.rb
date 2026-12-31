module WAV
  class FormatError < StandardError; end

  class Reader
    attr_reader :sample_rate

    # +io+ needs read(size). Reads up to the first sample.
    def initialize(io)
      @io = io
      head = read_fully(12)
      raise FormatError, "not a RIFF WAVE file" if head.byteslice(0, 4) != "RIFF" || head.byteslice(8, 4) != "WAVE"

      @sample_rate = 0
      while true
        head = read_fully(8)
        raise FormatError, "no data chunk" if head.bytesize < 8

        id = head.byteslice(0, 4)
        size = integer(head, 4, 4)
        break if id == "data"

        if id == "fmt "
          read_format(size)
        else
          skip(size)
        end
        skip(size & 1)
      end
      raise FormatError, "no fmt chunk before the data chunk" if @sample_rate == 0

      @left = size
    end

    # The next +samples+ samples, fewer at the end, or nil after it.
    def read(samples)
      raise ArgumentError, "samples must be 1 or more" if samples < 1

      size = samples * 2
      size = @left if size > @left
      pcm = read_fully(size)
      # a file cut short ends the data, and half a sample is none
      @left = pcm.bytesize < size ? 0 : @left - size
      size = pcm.bytesize
      size -= size & 1
      size == 0 ? nil : pcm.byteslice(0, size)
    end

    private

    def read_format(size)
      raise FormatError, "fmt chunk of #{size} bytes" if size < 16

      format = read_fully(16)
      raise FormatError, "the file ends in its fmt chunk" if format.bytesize < 16

      skip(size - 16)
      tag = integer(format, 0, 2)
      channels = integer(format, 2, 2)
      bits = integer(format, 14, 2)
      if tag != 1 || channels != 1 || bits != 16
        raise FormatError, "format #{tag}, #{channels} channels, #{bits} bits; only format 1 (PCM), 1 channel, 16 bits is read"
      end
      @sample_rate = integer(format, 4, 4)
    end

    # +size+ bytes, or those left before the end of the file.
    def read_fully(size)
      data = ""
      while data.bytesize < size
        part = @io.read(size - data.bytesize)
        break if part.nil? || part.bytesize == 0

        data << part
      end
      data
    end

    def skip(size)
      while size > 0
        part = read_fully(size < 256 ? size : 256)
        break if part.bytesize == 0

        size -= part.bytesize
      end
    end

    # The little-endian integer of +size+ bytes at +at+. A size a 32-bit Integer cannot hold, which a
    # recorder writes for a length it does not know, becomes 2**30 - 1.
    def integer(bytes, at, size)
      return 0x3FFFFFFF if size == 4 && bytes.getbyte(at + 3) > 0x3F

      v = 0
      i = size - 1
      while i >= 0
        v = v * 256 + bytes.getbyte(at + i)
        i -= 1
      end
      v
    end
  end

  class Writer
    # +io+ needs write(string) and seek(position), and is at its start.
    def initialize(io, sample_rate:)
      @io = io
      @size = 0
      @closed = false
      io.write("RIFF" + bytes(36, 4) + "WAVEfmt " + bytes(16, 4) + bytes(1, 2) + bytes(1, 2) +
               bytes(sample_rate, 4) + bytes(sample_rate * 2, 4) + bytes(2, 2) + bytes(16, 2) +
               "data" + bytes(0, 4))
    end

    # Appends +pcm+ and returns its size in bytes.
    def write(pcm)
      raise IOError, "closed WAV::Writer" if @closed

      @io.write(pcm)
      @size += pcm.bytesize
      pcm.bytesize
    end

    # Writes the sizes into the header. The caller closes +io+.
    def close
      return if @closed

      @closed = true
      @io.write("\0") if @size & 1 == 1
      @io.seek(4)
      @io.write(bytes(36 + @size + (@size & 1), 4))
      @io.seek(40)
      @io.write(bytes(@size, 4))
      nil
    end

    private

    # +value+ as +size+ little-endian bytes.
    def bytes(value, size)
      out = "\0" * size
      i = 0
      while i < size
        out.setbyte(i, value & 255)
        value >>= 8
        i += 1
      end
      out
    end
  end
end
