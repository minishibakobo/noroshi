module Morse
  # Raises ArgumentError unless the computation can hold this setting.
  # @private
  def self.check(wpm)
    raise ArgumentError, "wpm must be 1..100" if wpm < 1 || wpm > 100
  end

  class Encoder
    def initialize(wpm:)
      Morse.check(wpm)

      @wpm = wpm
    end

    # +text+ as light, with the darkness of a space after it.
    def encode(text)
      at = MorseKernel.unknown(text)
      raise ArgumentError, "no Morse code for #{text.byteslice(at, 4)[0]}" if at >= 0

      MorseKernel.encode(text, @wpm)
    end
  end

  class Decoder
    def initialize(wpm:)
      Morse.check(wpm)

      @state = MorseKernel.init(wpm)
    end

    # Takes the next +blinks+, cut anywhere, and returns the text that ended in them.
    def decode(blinks)
      out = MorseKernel.step(@state, blinks)
      size = @state.bytesize
      @state = out.byteslice(0, size)
      out.byteslice(size, out.bytesize - size)
    end
  end
end
