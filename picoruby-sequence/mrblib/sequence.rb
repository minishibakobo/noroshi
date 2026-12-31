module Sequence
  # The bytes that stand before each message: its session and its number, 2 bytes each.
  # @private
  HEAD = 4

  class Encoder
    # +session+, 0 to 65535, tells the messages of this sender from those of any other. Who begins to
    # count again needs another one, such as a random number.
    def initialize(session:)
      raise ArgumentError, "session must be 0..65535" if session < 0 || session > 65_535

      @session = session
      @number = 0
    end

    # +bytes+ with the next number before them. After 65536 messages it goes on with the next session.
    def encode(bytes)
      head = "\0" * HEAD
      head.setbyte(0, @session >> 8)
      head.setbyte(1, @session & 255)
      head.setbyte(2, @number >> 8)
      head.setbyte(3, @number & 255)
      @number += 1
      if @number == 65_536
        @number = 0
        @session = (@session + 1) & 65_535
      end
      head << bytes
    end
  end

  class Decoder
    # The number of the last message that was new, from 0, or nil before the first.
    attr_reader :number

    # It remembers which of the last +window+ numbers came. What is older counts as seen.
    def initialize(window: 256)
      raise ArgumentError, "window must be 1..65536" if window < 1 || window > 65_536

      @window = window
      @session = nil
      @number = nil
      @highest = -1
      # a 1 at the rest of each number that came
      @came = "\0" * window
    end

    # The message in +bytes+, or nil if it was there before or is none. A message of another session
    # begins that one, and forgets the last.
    def decode(bytes)
      return nil if bytes.bytesize < HEAD || seen?(bytes)

      session = word(bytes, 0)
      if session != @session
        @session = session
        @highest = -1
        @came = "\0" * @window
      end
      number = word(bytes, 2)
      if number > @highest
        # the places of the numbers between the two are used again
        skipped = number - @highest - 1
        skipped = @window if skipped > @window
        skipped.times { |i| @came.setbyte((number - 1 - i) % @window, 0) }
        @highest = number
      end
      @came.setbyte(number % @window, 1)
      @number = number
      bytes.byteslice(HEAD, bytes.bytesize - HEAD)
    end

    # Whether the message in +bytes+ was there before. Its number is enough to ask.
    def seen?(bytes)
      return false if bytes.bytesize < HEAD || word(bytes, 0) != @session

      number = word(bytes, 2)
      return false if number > @highest

      number <= @highest - @window || @came.getbyte(number % @window) == 1
    end

    # The numbers below the highest one that did not come, as far back as it remembers.
    def missing
      numbers = []
      number = @highest - @window + 1
      number = 0 if number < 0
      while number < @highest
        numbers << number if @came.getbyte(number % @window) == 0
        number += 1
      end
      numbers
    end

    private

    def word(bytes, at)
      bytes.getbyte(at) << 8 | bytes.getbyte(at + 1)
    end
  end
end
