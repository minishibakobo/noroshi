module FMSim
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

  # Angles are in 1/65536 of a turn, and sines and cosines in 1/16384.
  # @private
  module Angle
    # A quarter of a sine in 64 steps.
    SINE = [
    0, 402, 804, 1205, 1606, 2006, 2404, 2801, 3196, 3590, 3981, 4370, 4756,
    5139, 5520, 5897, 6270, 6639, 7005, 7366, 7723, 8076, 8423, 8765, 9102, 9434,
    9760, 10080, 10394, 10702, 11003, 11297, 11585, 11866, 12140, 12406, 12665, 12916, 13160,
    13395, 13623, 13842, 14053, 14256, 14449, 14635, 14811, 14978, 15137, 15286, 15426, 15557,
    15679, 15791, 15893, 15986, 16069, 16143, 16207, 16261, 16305, 16340, 16364, 16379, 16384
    ]

    def self.sine(angle)
      angle &= 65_535
      return -sine(angle - 32_768) if angle >= 32_768

      angle = 32_768 - angle if angle > 16_384
      step = angle >> 8
      return SINE[64] if step == 64

      SINE[step] + ((SINE[step + 1] - SINE[step]) * (angle & 255) >> 8)
    end

    # The angle of the point (x, y), -32768 to 32768, within 1/4 of a degree.
    def self.of(x, y)
      return 0 if x == 0 && y == 0

      wide = x < 0 ? -x : x
      high = y < 0 ? -y : y
      if wide >= high
        angle = arc(high * 1024 / wide)
      else
        angle = 16_384 - arc(wide * 1024 / high)
      end
      angle = 32_768 - angle if x < 0
      y < 0 ? -angle : angle
    end

    # The angle whose tangent is +ratio+ / 1024, up to 1.
    def self.arc(ratio)
      ratio * (8192 + 2847 * (1024 - ratio) / 1024) / 1024
    end
  end

  class Path
    # What happens to a sound on its way:
    # - +pre_emphasis+: the transmitter makes high tones stronger, 750 microseconds
    # - +deviation+: how many Hz a tone of 2200 Hz with an amplitude of 12000 moves the carrier. More
    #   than +limit+ Hz is cut off
    # - +offset+: how many Hz the receiver is beside the transmitter
    # - +cut_ms+: for so long at the start nothing of the transmitter is heard
    # - +cn+: how many dB the carrier is over the noise that the receiver's filter lets through
    # - +de_emphasis+: the receiver makes high tones weaker again
    # Before and after the sound there are +around_ms+ of the noise without a carrier.
    def initialize(sample_rate:, seed: 1, cn: 40, offset: 0, cut_ms: 0, around_ms: 100, deviation: 3000, limit: 5000,
                   pre_emphasis: true, de_emphasis: true)
      raise ArgumentError, "sample_rate must be 20000..48000" if sample_rate < 20_000 || sample_rate > 48_000
      raise ArgumentError, "cn must be 0..60" if cn < 0 || cn > 60

      @random = Random.new(seed)
      @rate = sample_rate
      @offset = offset
      @cut = sample_rate * cut_ms / 1000
      @around = sample_rate * around_ms / 1000
      @deviation = deviation
      @limit = limit
      @pre_emphasis = pre_emphasis
      @de_emphasis = de_emphasis
      # samples in 750 microseconds
      @emphasis = sample_rate * 3 / 4000
      @filter = filter(sample_rate)
      @noise = noise(cn)
    end

    # +pcm+, a whole transmission, as it comes out of the receiver.
    def pass(pcm)
      count = pcm.bytesize / 2
      total = count + @around * 2
      out = "\0" * (total * 2)
      taps = @filter.size
      # the last samples of the carrier and its noise, twice in a row to have them in one piece
      east = Array.new(taps * 2, 0)
      north = Array.new(taps * 2, 0)
      at = 0
      phase = 0
      before = 0
      last_x = 0
      last_y = 0
      steady = 0
      soft = 0
      low = 0
      # the filter gives a sample when half of it has passed
      late = taps / 2
      i = -@around
      while i < count + @around + late
        x = 0
        y = 0
        if i >= 0 && i < count
          v = sample(pcm, i)
          phase = (phase + shift(v, before)) & 65_535
          before = v
          if i >= @cut
            x = Angle.sine(phase + 16_384) >> 3
            y = Angle.sine(phase) >> 3
          end
        end
        east[at] = east[at + taps] = x + (@random.normal * @noise >> 10)
        north[at] = north[at + taps] = y + (@random.normal * @noise >> 10)
        at = at + 1 == taps ? 0 : at + 1

        x = 0
        y = 0
        n = 0
        while n < taps
          x += east[at + n] * @filter[n]
          y += north[at + n] * @filter[n]
          n += 1
        end
        x >>= 10
        y >>= 10
        # how far the carrier turned since the last sample, in Hz
        hz = Angle.of(x * last_x + y * last_y, y * last_x - x * last_y) * (@rate / 16) / 4096
        last_x = x
        last_y = y

        v = hz * 12_000 / @deviation
        if @de_emphasis
          # 10.4 is what the emphasis does to 2200 Hz
          soft += (v * 16 - soft) / (1 + @emphasis)
          v = soft * 104 / 160
        end
        # 300 to 3000 Hz
        steady += (v * 16 - steady) * 236 / (@rate / 8)
        low += ((v * 16 - steady) - low) * 10 / (10 + @rate / 1885)
        put(out, i + @around - late, low / 16) if i + @around >= late
        i += 1
      end
      out
    end

    private

    # How far the sample +v+ after +before+ turns the carrier.
    def shift(v, before)
      v = (v + @emphasis * (v - before)) * 10 / 104 if @pre_emphasis
      hz = v * @deviation / 12_000
      hz = @limit if hz > @limit
      hz = -@limit if hz < -@limit
      (hz + @offset) * 4096 / (@rate / 16)
    end

    # A lowpass of 6000 Hz on either side of the carrier, with a sum of about 1024.
    def filter(rate)
      half = rate / 3000
      taps = []
      (half * 2 + 1).times do |i|
        n = i - half
        window = 16_384 + Angle.sine(16_384 + n * 32_768 / (half + 1))
        # sin(2 pi 6000 / rate * n) / n, which is 2 pi 6000 / rate for 0
        wave = n == 0 ? 37_699 * 16_384 / rate : Angle.sine(n * 6000 * 1024 / rate * 64) / n
        taps << window * wave / 32_768
      end
      sum = 0
      taps.each { |tap| sum += tap }
      taps.map { |tap| tap * 1024 / sum }
    end

    # The RMS of the noise on either axis before the filter, for a carrier of 2048.
    def noise(decibels)
      # the root of the sum of the squares is what the filter leaves of white noise
      squares = 0
      @filter.each { |tap| squares += tap * tap }
      root = 1
      root += 1 while root * root < squares
      level = 2048 * 724 / root
      # a dB is a factor of 1.122
      decibels.times { level = level * 1000 / 1122 }
      level
    end

    def sample(pcm, i)
      v = pcm.getbyte(i * 2) + (pcm.getbyte(i * 2 + 1) << 8)
      v > 32_767 ? v - 65_536 : v
    end

    def put(pcm, i, v)
      v = 32_767 if v > 32_767
      v = -32_768 if v < -32_768
      pcm.setbyte(i * 2, v & 255)
      pcm.setbyte(i * 2 + 1, (v >> 8) & 255)
      nil
    end
  end
end
