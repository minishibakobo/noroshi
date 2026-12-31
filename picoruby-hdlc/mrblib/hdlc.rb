module HDLC
  class Encoder
    # Each frame has +head+ flags before it and +tail+ after it.
    def initialize(head: 4, tail: 2)
      raise ArgumentError, "head and tail need a flag each" if head < 1 || tail < 1

      @head = head
      @tail = tail
    end

    # The bits of one frame that holds +message+.
    def encode(message)
      raise ArgumentError, "empty message" if message.bytesize == 0

      HDLCKernel.encode(message, @head, @tail)
    end
  end

  class Decoder
    # Takes messages of up to +max_size+ bytes. With +repair+ a frame with one wrong bit is put right,
    # and then a broken frame is taken for a right one more often: see repaired.
    def initialize(max_size: 256, repair: false)
      raise ArgumentError, "max_size must be 1 or more" if max_size < 1
      raise ArgumentError, "with repair max_size must be 4000 or less" if repair && max_size > 4000

      @state = HDLCKernel.init(max_size, repair)
    end

    # Takes the next +bits+, cut anywhere, and returns the messages that ended in them.
    def decode(bits)
      out = HDLCKernel.step(@state, bits)
      at = @state.bytesize
      @state = out.byteslice(0, at)
      messages = []
      while at < out.bytesize
        size = HDLCKernel.size_at(out, at)
        messages << out.byteslice(at + 4, size)
        at += 4 + size
      end
      messages
    end

    # The number of broken frames so far.
    def dropped
      HDLCKernel.dropped(@state)
    end

    # The number of frames so far in which a bit was turned to make them right. Of frames broken in
    # another way about one in 65536 / (8 * size + 16) becomes a wrong message among them.
    def repaired
      HDLCKernel.repaired(@state)
    end
  end
end
