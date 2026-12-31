module BitSim
  # The same numbers on every VM for the same seed: Marsaglia's multiply-with-carry.
  class Random
    def initialize(seed)
      raise ArgumentError, "seed must be 1..1000000000" if seed < 1 || seed > 1_000_000_000

      @state = 362_436_069 ^ seed
    end

    # An Integer of 0..65535.
    def next16
      @state = 18_000 * (@state & 65_535) + (@state >> 16)
      @state & 65_535
    end

    # Whether something that happens +rate+ times in 10000 happens now.
    def happens?(rate)
      ((next16 & 16_383) << 16 | next16) % 10_000 < rate
    end
  end

  class Path
    # The bits turned over, dropped and added so far.
    attr_reader :flipped, :dropped, :added

    # Out of 10000 bits, +flip+ are turned over, +drop+ are missing and +extra+ random ones are added.
    def initialize(flip: 0, drop: 0, extra: 0, seed: 1)
      [flip, drop, extra].each { |rate| raise ArgumentError, "a rate must be 0..10000" if rate < 0 || rate > 10_000 }

      @random = Random.new(seed)
      @flip = flip
      @drop = drop
      @extra = extra
      @flipped = 0
      @dropped = 0
      @added = 0
    end

    # The next +bits+ as they arrive. Bits cut anywhere have the same errors.
    def pass(bits)
      out = "\0" * (bits.bytesize * 2)
      size = 0
      i = 0
      while i < bits.bytesize
        bit = bits.getbyte(i)
        i += 1
        if @random.happens?(@extra)
          out.setbyte(size, @random.next16 & 1)
          size += 1
          @added += 1
        end
        if @random.happens?(@drop)
          @dropped += 1
          next
        end
        if @random.happens?(@flip)
          bit = 1 - bit
          @flipped += 1
        end
        out.setbyte(size, bit)
        size += 1
      end
      out.byteslice(0, size)
    end
  end
end
