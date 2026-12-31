# Sends numbered messages without a pause and reads them, to measure how much a way carries. speed.js has
# what it calls, and counts.

# Bytes that look like any data: the next number of a simple series, a byte of each.
class Filler
  def initialize
    @state = 1
  end

  def bytes(count)
    out = "\0" * count
    count.times do |i|
      @state = (@state * 1103 + 12_345) % 1_048_573
      out.setbyte(i, @state >> 8 & 255)
    end
    out
  end
end

# A code holds its number, how many there are, how many are in a picture and how many pictures come in a
# second. After all of them the first comes again.
class Codes
  HEAD = 6

  def initialize
    @filler = Filler.new
    @finders = {}
    @decoder = QR::Decoder.new(margin: 0)
  end

  # Writes the dots of +count+ codes.
  def make(version, count, tiles, rate)
    encoder = QR::Encoder.new(version: version)
    size = encoder.capacity - HEAD
    start = PAGE.now
    File.open("/codes", "wb") do |file|
      count.times do |i|
        head = (i >> 8).chr + (i & 255).chr + (count >> 8).chr + (count & 255).chr + tiles.chr + rate.chr
        file.write(encoder.encode(head + @filler.bytes(size)))
        PAGE.making(i + 1, count)
        sleep 0.001
      end
    end
    PAGE.made(encoder.side, (PAGE.now - start) / count)
  end

  # Reads the picture that is there.
  def read(size)
    finder = @finders[size] ||= begin
      width, height = size.split(" ").map { |places| places.to_i }
      # camera.js has a few sizes, but a window that changes its own would need more and more
      @finders.clear if @finders.size >= 8
      QRImage::Finder.new(width: width, height: height)
    end
    picture = File.open("/picture", "rb") { |file| file.read }
    start = PAGE.now
    found = finder.find(picture)
    texts = found.map { |dots| @decoder.decode(dots) }.compact
    spent = PAGE.now - start
    texts.each do |text|
      next if text.bytesize <= HEAD

      a, b, c, d, tiles, rate = text.byteslice(0, HEAD).bytes
      PAGE.code(a * 256 + b, c * 256 + d, tiles, rate, text.bytesize - HEAD)
    end
    PAGE.looked(found.size, texts.size, spent)
  end
end

# A message holds its number and when it begins to sound, in ms of a clock that both sides have if they are
# on one computer.
class Sounds
  HEAD = 8

  def initialize
    @filler = Filler.new
  end

  def tune(rate, baud, mark, space, squelch)
    settings = { sample_rate: rate, baud: baud, mark: mark, space: space }
    @rate = rate
    @baud = baud
    @modulator = FSK::Modulator.new(amplitude: 24_000, **settings)
    @demodulator = FSK::Demodulator.new(squelch: squelch, **settings)
    @encoder = HDLC::Encoder.new(head: 2, tail: 1)
    @decoder = HDLC::Decoder.new(max_size: 2048)
    @number = 0
  end

  # The sound of messages of +size+ bytes besides the head for a second or more, of which the first begins
  # at +at+.
  def make(size, at)
    bits = ""
    while bits.bytesize < @baud
      now = at + bits.bytesize * 1000 / @baud
      bits << @encoder.encode(number(@number) + number(now) + @filler.bytes(size))
      @number += 1
    end
    File.open("/spoken", "wb") { |file| file.write(@modulator.modulate(bits)) }
    PAGE.play(@number, bits.bytesize * 1.0 / @baud)
  end

  def read
    pcm = File.open("/heard", "rb") { |file| file.read }
    start = PAGE.now
    at = 0
    # in pieces of 10 ms, to tell when a message ended
    piece = @rate / 100 * 2
    while at < pcm.bytesize
      @decoder.decode(@demodulator.demodulate(pcm.byteslice(at, piece))).each do |text|
        next if text.bytesize <= HEAD

        PAGE.message(value(text, 0), value(text, 4), text.bytesize - HEAD, (at + piece) / 2)
      end
      at += piece
    end
    PAGE.listened(PAGE.now - start, @decoder.dropped)
  end

  private

  def number(value) = [24, 16, 8, 0].map { |shift| (value >> shift & 255).chr }.join

  def value(text, at) = text.byteslice(at, 4).bytes.inject(0) { |sum, byte| sum * 256 + byte }
end

codes = Codes.new
sounds = Sounds.new
PAGE.ready
loop do
  name, *values = PAGE.command.split(" ")
  values = values.map { |value| value.to_i }
  case name
  when "codes" then codes.make(*values)
  when "tune" then sounds.tune(*values)
  when "sound" then sounds.make(*values)
  when "hear" then sounds.read
  when "look" then codes.read(values.join(" "))
  end
  sleep name ? 0.001 : 0.005
rescue StandardError => e
  PAGE.problem("#{e.class}: #{e.message}")
end
