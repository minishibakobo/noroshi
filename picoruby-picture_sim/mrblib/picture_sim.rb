module PictureSim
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

    # A normal number with a standard deviation of 256: 12 even ones make it.
    def normal
      sum = -6 * 65_536
      12.times { sum += next16 }
      sum / 256
    end
  end

  class Camera
    # What it sees has +width+ times +height+ bytes. The picture before it fills +size+ percent of the
    # shorter side, is turned by +turn+ degrees, and leans back: its far edge looks +tilt+ percent
    # shorter, at the right with +sideways+ and else at the top. +x+ and +y+ move it, in places.
    #
    # Black looks as bright as +black+ and white as +white+, and what is around the picture as +around+.
    # The left edge of all is darker by +shade+ percent. Each place is an average with +blur+ places to
    # each side, and has a +noise+ of this standard deviation.
    def initialize(width:, height:, size: 80, turn: 0, tilt: 0, sideways: false, x: 0, y: 0, blur: 0, black: 30, white: 220,
                   around: 128, shade: 0, noise: 0, seed: 1)
      [[:width, width, 1, 4096], [:height, height, 1, 4096], [:size, size, 1, 400], [:turn, turn, -360, 360], [:tilt, tilt, 0, 80],
       [:x, x, -4096, 4096], [:y, y, -4096, 4096], [:blur, blur, 0, 50], [:black, black, 0, 255], [:white, white, 0, 255],
       [:around, around, 0, 255], [:shade, shade, 0, 100], [:noise, noise, 0, 255]].each do |name, value, least, most|
        raise ArgumentError, "#{name} must be #{least}..#{most}" if value < least || value > most
      end

      @width = width
      @height = height
      @size = size
      @turn = turn
      @tilt = tilt
      @sideways = sideways
      @x = x
      @y = y
      @blur = blur
      @black = black
      @white = white
      @around = around
      @shade = shade
      @noise = noise
      @random = Random.new(seed)
    end

    # What it sees of +picture+, whose rows have +width+ bytes, 0 for black to 255 for white.
    def take(picture, width:)
      seen = project(picture, width, picture.bytesize / width)
      if @blur > 0
        seen = average(seen, @width, @height, 1, @width)
        seen = average(seen, @height, @width, @width, 1)
      end
      expose(seen)
    end

    private

    # The sine of +degrees+ times 1024, from the formula of Bhaskara, which is at most 2 off.
    def sine(degrees)
      degrees %= 360
      return -sine(degrees - 180) if degrees >= 180

      part = degrees * (180 - degrees)
      4096 * part / (40_500 - part)
    end

    # The picture where it is before the camera. A place outside of it looks as what is around.
    def project(picture, width, height)
      sin = sine(@turn)
      cos = sine(@turn + 90)
      shorter = @width < @height ? @width : @height
      longer = width > height ? width : height
      # the side of the picture in halves of a place, as all lengths here
      side = shorter * @size * 2 / 100
      side = 1 if side < 1
      out = "\0" * (@width * @height)
      at = 0
      row = 0
      while row < @height
        v = row * 2 + 1 - @height - @y * 2
        column = 0
        while column < @width
          u = column * 2 + 1 - @width - @x * 2
          across = u * cos + v * sin
          down = v * cos - u * sin
          # 1024 in the middle, less where it is far. Below 64 it is behind the camera, or too far to
          # compute with.
          far = @sideways ? across : -down
          near = 1024 - far / side * @tilt * 2 / (200 - @tilt)
          # a length on the picture is the longer, the farther it is
          i = near >= 64 ? place(across, near, side, longer, width) : -1
          j = near >= 64 ? place(down, near, side, longer, height) : -1
          light = i < 0 || j < 0 ? @around : @black + (@white - @black) * picture.getbyte(j * width + i) / 255
          out.setbyte(at, light)
          at += 1
          column += 1
        end
        row += 1
      end
      out
    end

    # Which of +count+ places of the picture is +length+ from its middle, or -1.
    def place(length, near, side, longer, count)
      at = (length / near * longer * 2 / side + count) / 2
      at < 0 || at >= count ? -1 : at
    end

    # Averages along +lines+ of +size+ places that are +step+ bytes apart.
    def average(seen, size, lines, step, line)
      out = "\0" * seen.bytesize
      all = @blur * 2 + 1
      n = 0
      while n < lines
        from = n * line
        last = from + (size - 1) * step
        # the edge goes on outside
        sum = seen.getbyte(from) * (@blur + 1)
        i = 1
        while i <= @blur
          sum += seen.getbyte(i < size ? from + i * step : last)
          i += 1
        end
        i = 0
        while i < size
          out.setbyte(from + i * step, sum / all)
          sum += seen.getbyte(i + @blur + 1 < size ? from + (i + @blur + 1) * step : last)
          sum -= seen.getbyte(i - @blur > 0 ? from + (i - @blur) * step : from)
          i += 1
        end
        n += 1
      end
      out
    end

    def expose(seen)
      at = 0
      while at < seen.bytesize
        light = seen.getbyte(at)
        light -= light * @shade * (@width - 1 - at % @width) / ((@width - 1) * 100) if @shade > 0 && @width > 1
        light += @random.normal * @noise / 256 if @noise > 0
        light = 0 if light < 0
        light = 255 if light > 255
        seen.setbyte(at, light)
        at += 1
      end
      seen
    end
  end
end
