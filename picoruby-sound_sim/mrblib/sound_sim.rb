module SoundSim
  # The same numbers on every VM for the same seed: Marsaglia's multiply-with-carry.
  class Random
    def initialize(seed)
      raise ArgumentError, "seed must be 1..1000000000" if seed < 1 || seed > 1_000_000_000

      @state = 362_436_069 ^ seed
      @normal = nil
    end

    # An Integer of 0..65535.
    def next16
      @state = 18_000 * (@state & 65_535) + (@state >> 16)
      @state & 65_535
    end

    # A number of a normal distribution with a mean of 0 and an RMS of 1024, one of 4096 made once.
    def normal
      unless @normal
        @normal = []
        4096.times do
          sum = -393_210
          12.times { sum += next16 }
          @normal << (sum >> 6)
        end
      end
      @normal[next16 & 4095]
    end
  end

  class Path
    # What happens to a sound on its way, in this order:
    # - +ppm+: the clock of the sender is this many millionths fast
    # - +gain+: percent of its strength
    # - +clip+: the largest sample the speaker gives; what is beyond is cut off
    # - +lowpass+: the frequency in Hz from which higher tones get weaker, 6 dB an octave, or 0
    # - +echo+, +echo_us+: percent of its strength that comes again after that many microseconds
    # - +gap_ms+, +gap_every_ms+: silences of that length, at random and on average that often
    # - +noise+: the RMS of white noise
    def initialize(sample_rate:, seed: 1, ppm: 0, gain: 100, clip: 32_767, lowpass: 0, echo: 0, echo_us: 50_000,
                   gap_ms: 0, gap_every_ms: 1000, noise: 0)
      raise ArgumentError, "ppm must be -100000..100000" if ppm < -100_000 || ppm > 100_000
      raise ArgumentError, "gap_every_ms must be 1..30000" if gap_every_ms < 1 || gap_every_ms > 30_000

      @random = Random.new(seed)
      @ppm = ppm
      @gain = gain
      @clip = clip
      @echo = echo
      @echo_samples = sample_rate / 100 * echo_us / 10_000
      @gap = sample_rate * gap_ms / 1000
      @per_ms = sample_rate / 1000
      @gap_every = gap_every_ms
      @noise = noise
      # 1 - e**-x of x = 2 pi lowpass / sample_rate, in 1/1024
      x = lowpass * 6434 / sample_rate
      @smooth = lowpass == 0 ? 1024 : x * 1024 / (1024 + x / 2 + x * x / 12_288)
    end

    # +pcm+, a whole sound, as it arrives.
    def pass(pcm)
      direct = sent(pcm)
      count = direct.bytesize / 2
      gap_at = next_gap(0)
      out = "\0" * (count * 2)
      i = 0
      while i < count
        v = sample(direct, i)
        v += sample(direct, i - @echo_samples) * @echo / 100 if @echo != 0 && i >= @echo_samples
        if @gap > 0 && i >= gap_at
          v = 0
          gap_at = next_gap(i) if i >= gap_at + @gap
        end
        v += @random.normal * @noise / 1024 if @noise > 0
        v = 32_767 if v > 32_767
        v = -32_768 if v < -32_768
        put(out, i, v)
        i += 1
      end
      out
    end

    private

    # +pcm+ after the clock, the gain, the clipping and the lowpass.
    def sent(pcm)
      count = pcm.bytesize / 2
      # a clock 10% slow gives 1/9 more
      out = "\0" * ((count + count / 9 + 2) * 2)
      size = 0
      low = 0
      at = 0
      part = 0
      while at < count
        v = sample(pcm, at)
        v += (sample(pcm, at + 1) - v) * (part / 1000) / 1000 if part > 0 && at + 1 < count
        v = v * @gain / 100
        v = @clip if v > @clip
        v = -@clip if v < -@clip
        low += (v - low) * @smooth / 1024
        put(out, size, low)
        size += 1
        at += 1
        part += @ppm
        if part >= 1_000_000
          part -= 1_000_000
          at += 1
        elsif part < 0
          part += 1_000_000
          at -= 1
        end
      end
      out.byteslice(0, size * 2)
    end

    # The sample at which the next silence after +from+ begins.
    def next_gap(from)
      from + @random.next16 * @gap_every / 32_768 * @per_ms
    end

    def sample(pcm, i)
      v = pcm.getbyte(i * 2) + (pcm.getbyte(i * 2 + 1) << 8)
      v > 32_767 ? v - 65_536 : v
    end

    def put(pcm, i, v)
      pcm.setbyte(i * 2, v & 255)
      pcm.setbyte(i * 2 + 1, (v >> 8) & 255)
      nil
    end
  end
end
