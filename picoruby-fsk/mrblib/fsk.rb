module FSK
  # Raises ArgumentError unless the computation can hold these settings.
  # @private
  def self.check(sample_rate, baud, mark, space)
    raise ArgumentError, "sample_rate must be 1..192000" if sample_rate < 1 || sample_rate > 192_000
    raise ArgumentError, "baud must be 1 or more" if baud < 1
    [mark, space].each do |tone|
      raise ArgumentError, "a tone must be between 0 and half the sample rate" if tone < 1 || tone * 2 >= sample_rate
    end
  end

  class Modulator
    def initialize(sample_rate:, baud:, mark: 1200, space: 2200, amplitude: 12000)
      FSK.check(sample_rate, baud, mark, space)
      raise ArgumentError, "amplitude must be 0..32767" if amplitude < 0 || amplitude > 32767

      @sample_rate = sample_rate
      @baud = baud
      @mark = mark
      @space = space
      @amplitude = amplitude
    end

    # +bits+ as PCM: 1 is the mark tone and 0 the space tone, without a jump between them.
    def modulate(bits)
      FSKKernel.modulate(bits, @sample_rate, @baud, @mark, @space, @amplitude)
    end
  end

  class Demodulator
    def initialize(sample_rate:, baud:, mark: 1200, space: 2200, squelch: 35)
      FSK.check(sample_rate, baud, mark, space)
      slot = baud * 8
      raise ArgumentError, "a bit must have 8..2048 samples" if sample_rate < slot || sample_rate > slot * 256
      raise ArgumentError, "squelch must be 0..100" if squelch < 0 || squelch > 100

      @state = FSKKernel.init(sample_rate, baud, mark, space, squelch)
    end

    # Takes the next +pcm+, cut anywhere, and returns the bits read from it.
    def demodulate(pcm)
      out = FSKKernel.step(@state, pcm)
      size = @state.bytesize
      @state = out.byteslice(0, size)
      out.byteslice(size, out.bytesize - size)
    end

    # Whether the other side is sending.
    def carrier?
      FSKKernel.carrier?(@state)
    end
  end
end
