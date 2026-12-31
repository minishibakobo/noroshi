# The compiled kernels against the same Ruby on the VM, which run.rb loads as RubyHDLCKernel,
# RubyFSKKernel, RubyOOKKernel, RubyMorseKernel,
# RubyLightKernel, RubyNRZIKernel, RubyAX25Kernel,
# RubyIshKernel, RubyZmodemKernel, RubyConvolutionalCodeKernel, RubyReedSolomonKernel,
# RubyQRKernel and RubyT4Kernel.
class KernelTest < Picotest::Test
  def random(n)
    @seed = 18000 * (@seed & 65535) + (@seed >> 16)
    (@seed & 65535) % n
  end

  def random_bytes(size, range = 256)
    out = "\0" * size
    i = 0
    while i < size
      out.setbyte(i, random(range))
      i += 1
    end
    out
  end

  # The number of feeds of +input+, cut in random pieces of up to +most+ bytes, whose new state or
  # output differs.
  def differences(ruby, native, state, input, most)
    states = [state, state]
    size = state.bytesize
    wrong = 0
    at = 0
    while at < input.bytesize
      piece = input.byteslice(at, 1 + random(most))
      a = ruby.step(states[0], piece)
      b = native.step(states[1], piece)
      wrong += 1 if a != b
      states = [a.byteslice(0, size), b.byteslice(0, size)]
      at += piece.bytesize
    end
    wrong
  end

  def setup
    @seed = 362436069
  end

  def test_the_kernels_are_compiled
    assert_false HDLCKernel.respond_to?(:get)
    assert_false FSKKernel.respond_to?(:get)
    assert_false OOKKernel.respond_to?(:get)
    assert_false MorseKernel.respond_to?(:get)
    assert_false LightKernel.respond_to?(:get)
    assert_false AX25Kernel.respond_to?(:letter?)
    assert_false IshKernel.respond_to?(:seal)
    assert_false ZmodemKernel.respond_to?(:crc16)
    assert_false ConvolutionalCodeKernel.respond_to?(:parity)
    assert_false ReedSolomonKernel.respond_to?(:times)
    assert_false QRKernel.respond_to?(:times)
    assert_false T4Kernel.respond_to?(:get)
    assert(RubyHDLCKernel.respond_to?(:get))
    assert(RubyFSKKernel.respond_to?(:get))
    assert(RubyOOKKernel.respond_to?(:get))
    assert(RubyMorseKernel.respond_to?(:get))
    assert(RubyLightKernel.respond_to?(:get))
  end

  def test_fsk_modulate
    [[8000, 100, 1200, 2200, 12000], [44100, 300, 1200, 2200, 32767], [48000, 1200, 1650, 1850, 1]].each do |settings|
      bits = random_bytes(200, 2)
      assert(RubyFSKKernel.modulate(bits, *settings) == FSKKernel.modulate(bits, *settings))
    end
  end

  def test_fsk_step
    [[8000, 100, 1200, 2200, 35], [44100, 300, 1200, 2200, 20], [16000, 1200, 1200, 2200, 0]].each do |settings|
      state = RubyFSKKernel.init(*settings)
      assert(state == FSKKernel.init(*settings))
      rate, baud, mark, space = settings
      signal = RubyFSKKernel.modulate(random_bytes(baud, 2), rate, baud, mark, space, 9000)
      noise = random_bytes(20_001)
      assert_equal 0, differences(RubyFSKKernel, FSKKernel, state, signal + noise + signal, 1500)
    end
  end

  def test_qr
    [[1, 0], [2, 1], [5, 2], [7, 3], [10, 1]].each do |version, level|
      assert_equal RubyQRKernel.capacity(version, level), QRKernel.capacity(version, level)
      bytes = random_bytes(QRKernel.capacity(version, level) - random(5))
      [-1, random(8)].each do |mask|
        dots = RubyQRKernel.encode(bytes, version, level, mask)
        assert(dots == QRKernel.encode(bytes, version, level, mask))
        assert("\1" + bytes == QRKernel.decode(dots, 17 + 4 * version))
        # with a few wrong dots, with many, and all by chance
        [8, 60, 400, 0].each do |count|
          count.times { at = random(dots.bytesize); dots.setbyte(at, 1 - dots.getbyte(at)) }
          dots = random_bytes(dots.bytesize, 2) if count == 0
          assert(RubyQRKernel.decode(dots, 17 + 4 * version) == QRKernel.decode(dots, 17 + 4 * version))
        end
      end
    end
  end

  def test_t4
    assert_equal RubyT4Kernel.marks(3), T4Kernel.marks(3)
    [1, 37, 200].each do |width|
      dots = random_bytes(width * 20, 2)
      # longer runs in half of them
      (width * 10).times { |i| dots.setbyte(i, i / 7 & 1) }
      code = RubyT4Kernel.encode(dots, width)
      assert(code == T4Kernel.encode(dots, width))
      state = RubyT4Kernel.init(width)
      assert(state == T4Kernel.init(width))
      hurt = code + ""
      20.times { hurt.setbyte(random(hurt.bytesize), random(2)) }
      input = code + hurt + random_bytes(2000, 2) + RubyT4Kernel.marks(6)
      assert_equal 0, differences(RubyT4Kernel, T4Kernel, state, input, 100)
      assert(T4Kernel.step(state, input).bytesize > state.bytesize)
    end
  end

  def test_hdlc_encode
    wrong = 0
    100.times do
      message = random_bytes(1 + random(60))
      head = 1 + random(5)
      tail = 1 + random(3)
      wrong += 1 if RubyHDLCKernel.encode(message, head, tail) != HDLCKernel.encode(message, head, tail)
    end
    assert_equal 0, wrong
  end

  def test_hdlc_step
    state = RubyHDLCKernel.init(40, false)
    assert(state == HDLCKernel.init(40, false))
    input = ""
    60.times { input << RubyHDLCKernel.encode(random_bytes(1 + random(45)), 1, 1) << random_bytes(random(50), 2) }
    # with 1 of 200 bits wrong
    (input.bytesize / 200).times do
      at = random(input.bytesize)
      input.setbyte(at, 1 - input.getbyte(at))
    end
    assert_equal 0, differences(RubyHDLCKernel, HDLCKernel, state, input, 300)
    out = HDLCKernel.step(state, input)
    assert(out.bytesize > state.bytesize)
    assert(HDLCKernel.dropped(out) > 0)
    assert_equal RubyHDLCKernel.dropped(out), HDLCKernel.dropped(out)
  end

  # +count+ times of light, on and off, of up to +most+ microseconds.
  def random_blinks(count, most)
    out = ""
    count.times do
      time = random(most)
      time = -time if random(2) == 0
      out << RubyOOKKernel.modulate("\0", 1)
      RubyOOKKernel.put(out, out.bytesize / 4 - 1, time)
    end
    out
  end

  def test_ook_modulate
    [1, 100, 300, 1200, 99_999].each do |baud|
      bits = random_bytes(500, 2)
      assert(RubyOOKKernel.modulate(bits, baud) == OOKKernel.modulate(bits, baud))
    end
    assert(RubyOOKKernel.modulate("\1" * 2500, 1) == OOKKernel.modulate("\1" * 2500, 1))
    assert_equal "", OOKKernel.modulate("", 100)
  end

  def test_ook_step
    [[100, 2100], [300, 5], [1200, 2100], [100_000, 30]].each do |baud, max_run|
      state = RubyOOKKernel.init(baud, max_run)
      assert(state == OOKKernel.init(baud, max_run))
      signal = RubyOOKKernel.modulate(random_bytes(500, 2), baud)
      # random bytes are times of up to 2**31 microseconds
      input = signal + random_blinks(500, 3_000_000 / baud) + random_bytes(401) + signal
      assert_equal 0, differences(RubyOOKKernel, OOKKernel, state, input, 40)
      assert(OOKKernel.step(state, signal).bytesize > state.bytesize)
    end
  end

  def test_light_step
    [[100, 1_000_000], [1, 64], [65_535, 1_000_000_000]].each do |contrast, memory|
      states = [RubyLightKernel.init(contrast, memory), LightKernel.init(contrast, memory)]
      assert(states[0] == states[1])
      size = states[0].bytesize
      wrong = 0
      seen = 0
      60.times do
        input = ""
        (1 + random(40)).times do
          time = random(50) == 0 ? random(65_535) * 15_000 : random(3000)
          value = random(20) == 0 ? random(65_536) : random(200) + (random(2) * 2000)
          reading = RubyLightKernel.reading(time, value)
          wrong += 1 if reading != LightKernel.reading(time, value)
          input << reading
        end
        a = RubyLightKernel.step(states[0], input)
        b = LightKernel.step(states[1], input)
        wrong += 1 if a != b
        ((a.bytesize - size) / 4).times do |i|
          seen += 1
          blinks = a.byteslice(size, a.bytesize)
          wrong += 1 if RubyLightKernel.time_at(blinks, i) != LightKernel.time_at(blinks, i)
        end
        states = [a.byteslice(0, size), b.byteslice(0, size)]
      end
      assert_equal 0, wrong
      assert(seen > 60)
    end
  end

  def test_nrzi
    bits = random_bytes(2000, 2)
    ["\0", "\1"].each do |level|
      assert(RubyNRZIKernel.encode(level, bits) == NRZIKernel.encode(level, bits))
      assert(RubyNRZIKernel.decode(level, bits) == NRZIKernel.decode(level, bits))
    end
    assert_false NRZIKernel.encode("\1", bits) == bits
  end

  def test_ax25
    ["N0CALL", "N0CALL-15", "N0CALL-16", "n", "", "A-", "A-1", "TOOLONG"].each do |text|
      assert_equal RubyAX25Kernel.address?(text), AX25Kernel.address?(text)
    end
    200.times do |i|
      info = random_bytes(random(60))
      frame = RubyAX25Kernel.encode("NOROSI N0CALL-12 WIDE1-1 WIDE2-2", info)
      assert(frame == AX25Kernel.encode("NOROSI N0CALL-12 WIDE1-1 WIDE2-2", info))
      # most with a wrong byte, and some cut short
      frame.setbyte(random(30), random(256)) if i > 20
      frame = frame.byteslice(0, random(40)) if i % 5 == 0
      header = RubyAX25Kernel.header(frame)
      assert_equal header, AX25Kernel.header(frame)
      assert(RubyAX25Kernel.info(frame) == AX25Kernel.info(frame)) if header != ""
    end
  end

  def test_ish
    [[0, 61], [1, 67], [58, 71], [200, 61], [3599, 61], [5000, 71], [5000, 67]].each do |size, l|
      data = random_bytes(size)
      check = RubyIshKernel.crc(0xFFFF, data, 0, size)
      assert_equal check, IshKernel.crc(0xFFFF, data, 0, size)
      ending = "\0" * 2
      ending.setbyte(0, (check >> 8) ^ 255)
      ending.setbyte(1, (check & 255) ^ 255)
      text = RubyIshKernel.head("a.bin", size, l) + RubyIshKernel.blocks(data + ending, l)
      assert(text == IshKernel.head("a.bin", size, l) + IshKernel.blocks(data + ending, l))
      # with lines lost and characters changed
      lines = text.split("\n")
      (lines.size / 40 + 1).times { lines.delete_at(4 + random(lines.size - 4)) if lines.size > 5 }
      text = "x\n" + lines.join("\r\n")
      text.setbyte(300 + random(text.bytesize - 300), 65)
      state = RubyIshKernel.init
      assert(state == IshKernel.init)
      assert_equal 0, differences(RubyIshKernel, IshKernel, state, text, 500)
      ended = RubyIshKernel.step(state, text).byteslice(0, state.bytesize)
      assert(RubyIshKernel.finish(ended) == IshKernel.finish(ended))
      assert_equal "a.bin", IshKernel.file_name(ended)
      assert_equal size, IshKernel.file_size(ended)
      assert_equal RubyIshKernel.phase(ended), IshKernel.phase(ended)
    end
  end

  def test_zmodem
    state = RubyZmodemKernel.init
    assert(state == ZmodemKernel.init)
    [[false, false], [false, true], [true, false], [true, true]].each do |wide, all|
      input = ""
      30.times do
        kind = random(19)
        position = random(65_536) * random(16_384)
        assert(RubyZmodemKernel.hex_header(kind, position) == ZmodemKernel.hex_header(kind, position))
        header = RubyZmodemKernel.header(kind, position, wide, all)
        assert(header == ZmodemKernel.header(kind, position, wide, all))
        data = random_bytes(random(200))
        letter = 104 + random(4)
        piece = RubyZmodemKernel.data(data, letter, wide, all)
        assert(piece == ZmodemKernel.data(data, letter, wide, all))
        input << random_bytes(random(5)) << header << piece << RubyZmodemKernel.hex_header(kind, position)
      end
      assert_equal 0, differences(RubyZmodemKernel, ZmodemKernel, state, input, 90)
      # with 1 of 100 bytes wrong
      (input.bytesize / 100).times { input.setbyte(random(input.bytesize), random(256)) }
      assert_equal 0, differences(RubyZmodemKernel, ZmodemKernel, state, input, 90)
      assert(ZmodemKernel.step(state, input).bytesize > state.bytesize + 100)
    end
  end

  def test_convolutional_code
    [[7, 0o171, 0o133], [3, 7, 5], [5, 0o23, 0o35]].each do |constraint, first, second|
      bits = random_bytes(400, 2)
      sent = RubyConvolutionalCodeKernel.encode(bits, constraint, first, second)
      assert(sent == ConvolutionalCodeKernel.encode(bits, constraint, first, second))
      40.times { sent.setbyte(random(sent.bytesize), random(2)) }
      2.times do |skip|
        state = RubyConvolutionalCodeKernel.init(constraint, first, second, skip)
        assert(state == ConvolutionalCodeKernel.init(constraint, first, second, skip))
        assert_equal 0, differences(RubyConvolutionalCodeKernel, ConvolutionalCodeKernel, state, sent, 200)
        state = RubyConvolutionalCodeKernel.step(state, sent).byteslice(0, state.bytesize)
        assert(RubyConvolutionalCodeKernel.finish(state) == ConvolutionalCodeKernel.finish(state))
      end
    end
  end

  def test_reed_solomon
    [[8, 2, 0x11D, 1], [20, 7, 0x187, 112], [239, 16, 0x11D, 0]].each do |settings|
      parts = settings[0] + settings[1]
      8.times do |i|
        bytes = random_bytes(settings[0] * 2)
        word = RubyReedSolomonKernel.encode(bytes, *settings)
        assert(word == ReedSolomonKernel.encode(bytes, *settings))
        marks = "\0" * (parts * 2)
        # up to one error more than can be corrected, half of them known
        (i * (settings[1] + 1) / 7).times do |j|
          place = random(parts * 2)
          word.setbyte(place, random(256))
          marks.setbyte(place, 1) if j % 2 == 0
        end
        assert(RubyReedSolomonKernel.decode(word, marks, *settings) == ReedSolomonKernel.decode(word, marks, *settings))
      end
    end
  end

  def test_morse_encode
    50.times do
      text = random_bytes(random(40), 59)
      text.bytesize.times { |i| text.setbyte(i, text.getbyte(i) + 32) }
      assert_equal RubyMorseKernel.unknown(text), MorseKernel.unknown(text)
      wpm = 1 + random(100)
      assert(RubyMorseKernel.encode(text, wpm) == MorseKernel.encode(text, wpm))
    end
  end

  def test_morse_step
    [1, 20, 100].each do |wpm|
      state = RubyMorseKernel.init(wpm)
      assert(state == MorseKernel.init(wpm))
      signal = RubyMorseKernel.encode("The quick brown fox (0123456789) jumps?", wpm)
      input = signal + random_blinks(500, 65535) + random_bytes(401) + signal
      assert_equal 0, differences(RubyMorseKernel, MorseKernel, state, input, 40)
      assert(MorseKernel.step(state, signal).bytesize > state.bytesize)
    end
  end
end
