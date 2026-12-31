# The gems joined from one end to the other, through the ways that sound_sim and light_sim imitate.

# Random messages, the same on every VM.
class Messages
  def initialize(seed = 362_436_069)
    @seed = seed
  end

  def next(size)
    message = "\0" * size
    size.times do |i|
      @seed = 18_000 * (@seed & 65_535) + (@seed >> 16)
      message.setbyte(i, @seed & 255)
    end
    message
  end
end

# Counts the wrong, missing and extra bits of what comes in after what went out.
class BitErrors
  attr_reader :sent, :wrong

  def initialize
    @sent = 0
    @wrong = 0
  end

  # +sent+ is one frame. Its first and its last flag are not counted, as a receiver may miss bits of
  # them, and what +got+ has before and after the rest is no error.
  def add(sent, got)
    sent = sent.byteslice(8, sent.bytesize - 16)
    @sent += sent.bytesize
    # the fewest errors that make a part of +got+, up to its bit j, of the bits so far
    row = Array.new(got.bytesize + 1, 0)
    sent.each_byte do |bit|
      corner = row[0]
      row[0] += 1
      j = 1
      while j < row.size
        best = got.getbyte(j - 1) == bit ? corner : corner + 1
        corner = row[j]
        best = corner + 1 if corner + 1 < best
        best = row[j - 1] + 1 if row[j - 1] + 1 < best
        row[j] = best
        j += 1
      end
    end
    @wrong += row.min
  end

  # Errors in 10000 bits.
  def rate
    @wrong * 10_000 / @sent
  end
end

# How bits differ from those sent.
class BitErrors
  # Why a frame of the bits +sent+ did not arrive as +got+: :one bit turned over, :scattered ones or a
  # :burst of them, a :slip where bits are missing or too many, or :gone if hardly any is left.
  def self.kind(sent, got)
    sent = sent.byteslice(8, sent.bytesize - 16)
    # as in add, but with all rows, to go back
    rows = [Array.new(got.bytesize + 1, 0)]
    sent.bytesize.times do |i|
      last = rows[-1]
      row = [i + 1]
      got.bytesize.times do |j|
        best = last[j] + (sent.getbyte(i) == got.getbyte(j) ? 0 : 1)
        best = last[j + 1] + 1 if last[j + 1] + 1 < best
        best = row[j] + 1 if row[j] + 1 < best
        row << best
      end
      rows << row
    end
    errors = rows[-1].min
    return :gone if errors * 5 > sent.bytesize

    # back to where the frame began
    ends = rows[-1].index(errors)
    j = ends
    i = sent.bytesize
    while i > 0
      if j > 0 && rows[i][j] == rows[i - 1][j - 1] + (sent.getbyte(i - 1) == got.getbyte(j - 1) ? 0 : 1)
        i -= 1
        j -= 1
      elsif rows[i][j] == rows[i - 1][j] + 1
        i -= 1
      else
        j -= 1
      end
    end
    return :slip if ends - j != sent.bytesize

    # it has as many bits as were sent, so each stands for one
    places = []
    sent.bytesize.times { |k| places << k if sent.getbyte(k) != got.getbyte(j + k) }
    return :one if places.size < 2

    # a burst has at least one wrong bit of five from its first to its last
    (places[-1] - places[0] + 1) <= places.size * 5 ? :burst : :scattered
  end
end

# A whole document over +protocol+, cut into frames of equal size with the codes that it names.
# +medium+ is :bits, :sound or :light, and +way+ what makes it bad. With the +squelch+ of 35 that FSK
# has by itself a receiver falls silent in noise that the codes could make up for, and bits that are
# missing are worse than wrong ones.
class DocumentLink
  # Bytes of a document in a frame.
  SIZE = 16

  def initialize(protocol, medium, burst: 0, seed: 1, squelch: 20, **way)
    @recovery = protocol.recovery_settings if protocol.recovery_kind
    @code = protocol.code_settings if protocol.code_kind
    @frame = protocol.frame_settings
    @modem = protocol.modem_settings
    @medium = medium
    @burst = burst
    @squelch = squelch
    @random = Messages.new(seed)
    @splitter = Fragment::Splitter.new(size: SIZE)
    @path = case medium
            when :bits then BitSim::Path.new(seed: seed, **way)
            when :sound then SoundSim::Path.new(sample_rate: @modem[:sample_rate], seed: seed, **way)
            else LightLink.new(**way)
            end
  end

  # The bits of +document+, whose size is a multiple of that of 8 frames if there is recovery.
  def bits(document)
    document = ReedSolomon::Encoder.new(**@recovery).encode(document) if @recovery
    frames = HDLC::Encoder.new(head: @frame[:head], tail: @frame[:tail])
    bits = @splitter.split(document).map { |piece| frames.encode(piece) }.join
    @code ? ConvolutionalCode::Encoder.new(**@code).encode(bits) : bits
  end

  # How long +document+ takes.
  def seconds(document) = bits(document).bytesize / @modem[:baud]

  # The document that comes out when +document+ goes in, or nil.
  def deliver(document)
    receiver = DocumentReceiver.new(@recovery, @code)
    transmit(bits(document)) { |bits| receiver.read(bits) }
    receiver.finish
    receiver.document
  end

  private

  def transmit(bits)
    case @medium
    when :bits
      if @burst > 0
        # bits of no meaning at some place
        noise = @random.next(@burst + 2)
        at = (noise.getbyte(0) * 256 + noise.getbyte(1)) % (bits.bytesize - @burst)
        @burst.times { |i| bits.setbyte(at + i, noise.getbyte(i + 2) >> 3 & 1) }
      end
      yield @path.pass(bits)
    when :sound
      quiet = "\0" * (@modem[:sample_rate] / 5 * 2)
      pcm = @path.pass(quiet + FSK::Modulator.new(**@modem).modulate(bits) + quiet)
      yield FSK::Demodulator.new(squelch: @squelch, **@modem).demodulate(pcm)
    else
      demodulator = OOK::Demodulator.new(baud: @modem[:baud])
      @path.show(OOK::Modulator.new(baud: @modem[:baud]).modulate(bits)) { |blinks| yield demodulator.demodulate(blinks) }
    end
  end
end

# The receiving side of a DocumentLink: bits to a document.
class DocumentReceiver
  attr_reader :document

  def initialize(recovery, code)
    @recovery = recovery
    @joiner = Fragment::Joiner.new
    # which bit is the first of two is not known, so both are tried, and the check value of HDLC tells
    @codes = code ? [0, 1].map { |skip| ConvolutionalCode::Decoder.new(skip: skip, **code) } : [nil]
    @frames = @codes.map { HDLC::Decoder.new }
  end

  def read(bits)
    @codes.each_with_index { |code, i| take(i, code ? code.decode(bits) : bits) }
  end

  # The bits have ended.
  def finish
    @codes.each_with_index { |code, i| take(i, code.finish) if code }
  end

  private

  def take(i, bits)
    @frames[i].decode(bits).each do |piece|
      whole = @joiner.join(piece)
      if @recovery
        # any 8 of the 10 pieces are enough
        next if @document || @joiner.missing.size > @recovery[:check]

        @document = ReedSolomon::Decoder.new(**@recovery).decode(@joiner.incomplete, @joiner.lost)
      elsif whole
        @document = whole
      end
    end
  end
end

# Pictures over +protocol+: rows of dots to sound and back. +way+ is what SoundSim::Path takes.
class PictureLink
  # The rows of the last picture that were damaged.
  attr_reader :damaged

  def initialize(protocol, repeat: nil, seed: 1, squelch: 35, **way)
    @width = protocol.picture_settings[:width]
    @repeat = repeat || protocol.picture_settings[:repeat]
    @modem = protocol.modem_settings
    @squelch = squelch
    @path = SoundSim::Path.new(sample_rate: @modem[:sample_rate], seed: seed, **way)
  end

  # The bits of the picture +dots+: some to let the demodulator find its time, the rows, and the end.
  def bits(dots)
    encoder = T4::Encoder.new(width: @width)
    out = "\1\0" * 8
    at = 0
    while at < dots.bytesize
      out << encoder.encode(dots.byteslice(at, @width) * @repeat)
      at += @width
    end
    out << encoder.finish
  end

  def seconds(dots) = bits(dots).bytesize / @modem[:baud]

  # The rows that come out when +dots+ go in, up to the end of the page.
  def deliver(dots)
    quiet = "\0" * (@modem[:sample_rate] / 5 * 2)
    pcm = @path.pass(quiet + FSK::Modulator.new(**@modem).modulate(bits(dots)) + quiet)
    demodulator = FSK::Demodulator.new(squelch: @squelch, **@modem)
    decoder = T4::Decoder.new(width: @width)
    rows = []
    at = 0
    while at < pcm.bytesize && !decoder.finished?
      rows += decoder.decode(demodulator.demodulate(pcm.byteslice(at, 1024)))
      at += 1024
    end
    @damaged = decoder.damaged
    rows
  end
end

# HDLC and BitSim alone: errors in the bits at given rates, and no sound or light. With +nrzi+ they
# are errors in the levels of NRZI. +errors+ is what BitSim::Path takes.
class BitLink
  attr_reader :arrived, :lost, :corrupt

  def initialize(nrzi: false, repair: false, **errors)
    @path = BitSim::Path.new(**errors)
    @levels = NRZI::Encoder.new if nrzi
    @bits = NRZI::Decoder.new if nrzi
    @encoder = HDLC::Encoder.new
    @decoder = HDLC::Decoder.new(repair: repair)
    @arrived = 0
    @lost = 0
    @corrupt = 0
  end

  # Sends +message+ after those before it, and counts whether it arrives, and what arrives that was
  # not sent: wrong messages that passed the check value.
  def deliver(message)
    bits = @encoder.encode(message)
    bits = @levels.encode(bits) if @levels
    bits = @path.pass(bits)
    bits = @bits.decode(bits) if @bits
    messages = @decoder.decode(bits)
    if messages.include?(message)
      @arrived += 1
    else
      @lost += 1
    end
    messages.each { |got| @corrupt += 1 if got != message }
    messages
  end
end

# The sending side of +protocol+: messages to sound. +source+ is its address if it has packets, and
# +head+ the flags before a frame if not those of the protocol.
class ProtocolSender
  def initialize(protocol, source: nil, head: nil)
    if protocol.packet_kind
      @packets = AX25::Encoder.new(source: source, destination: protocol.packet_settings[:destination])
    end
    frame = protocol.frame_settings
    @frames = HDLC::Encoder.new(head: head || frame[:head], tail: frame[:tail])
    @line = NRZI::Encoder.new if protocol.line_kind
    @modulator = FSK::Modulator.new(**protocol.modem_settings)
  end

  # The bits of the frame that holds +message+.
  def bits(message)
    message = @packets.encode(message) if @packets
    @frames.encode(message)
  end

  def sound(bits)
    bits = @line.encode(bits) if @line
    @modulator.modulate(bits)
  end
end

# The receiving side of +protocol+: sound to messages.
class ProtocolReceiver
  # All bits that were read.
  attr_reader :got

  def initialize(protocol)
    @demodulator = FSK::Demodulator.new(**protocol.modem_settings)
    @line = NRZI::Decoder.new if protocol.line_kind
    # 10 addresses, 2 bytes and 256 of information
    @frames = protocol.packet_kind ? HDLC::Decoder.new(max_size: 328) : HDLC::Decoder.new
    @packets = AX25::Decoder.new if protocol.packet_kind
    @got = ""
  end

  # The messages that end in the next +pcm+.
  def read(pcm)
    bits = @demodulator.demodulate(pcm)
    bits = @line.decode(bits) if @line
    @got << bits
    messages = @frames.decode(bits)
    return messages unless @packets

    frames = messages.map { |message| @packets.decode(message) }
    frames.compact.map { |frame| frame.info }
  end
end

# +protocol+ from a speaker to a microphone. +way+ is what SoundSim::Path takes.
class SoundLink
  # What the last message was as bits, and all bits that were read.
  attr_reader :bits, :got

  def initialize(protocol, **way)
    @protocol = protocol
    @rate = protocol.modem_settings[:sample_rate]
    @path = SoundSim::Path.new(sample_rate: @rate, **way)
  end

  # The messages that come out when +message+ goes in, between 0.2 s of silence.
  def deliver(message)
    sender = ProtocolSender.new(@protocol)
    @bits = sender.bits(message)
    quiet = "\0" * (@rate / 5 * 2)
    hear(@path.pass(quiet + sender.sound(@bits) + quiet))
  end

  private

  def hear(pcm)
    receiver = ProtocolReceiver.new(@protocol)
    messages = []
    at = 0
    while at < pcm.bytesize
      messages += receiver.read(pcm.byteslice(at, 1024))
      at += 1024
    end
    @got = receiver.got
    messages
  end
end

# +protocol+ from an FM transmitter to a receiver. +head+ is the number of flags at the start, and
# +way+ what FMSim::Path takes.
class RadioLink < SoundLink
  def initialize(protocol, head: nil, **way)
    @protocol = protocol
    @head = head || protocol.frame_settings[:head]
    @path = FMSim::Path.new(sample_rate: protocol.modem_settings[:sample_rate], **way)
  end

  # The messages that come out when +message+ goes in.
  def deliver(message)
    sender = ProtocolSender.new(@protocol, source: "N0CALL-1", head: @head)
    bits = sender.bits(message)
    # the flags are there to be lost, all but the last one
    @bits = bits.byteslice((@head - 1) * 8, bits.bytesize)
    hear(@path.pass(sender.sound(bits)))
  end
end

# An LED and a sensor. +way+ is what LightSim::Sensor takes. The sender's clock is +ppm+ millionths
# fast, and the receiver stands still for +stall+ microseconds about every 100 ms.
class LightLink
  def initialize(interval: 1000, ppm: 0, stall: 0, **way)
    @interval = interval
    @ppm = ppm
    @stall = stall
    @way = way
    @seed = 0
  end

  # Shows +blinks+ after 0.2 s of darkness and gives them as they are seen, 50 readings at a time.
  def show(blinks)
    @seed += 1
    clock = LightSim::Clock.new(step: 100, ppm: @ppm)
    led = LightSim::LED.new(clock: clock)
    clock.uptime_us while clock.time < 200_000
    Light::Writer.new(led, clock: clock).write(blinks)
    over = clock.time + 200_000

    clock = LightSim::Clock.new(step: 100, stall: @stall, seed: @seed)
    sensor = LightSim::Sensor.new(led.blinks, clock: clock, seed: @seed, **@way)
    reader = Light::Reader.new(sensor, clock: clock, interval: @interval)
    yield reader.read(50) while clock.time < over
  end
end

# HDLC and OOK over a LightLink.
class DataLight
  # What the last message was as bits, and all bits that were read.
  attr_reader :bits, :got

  def initialize(baud:, **way)
    @baud = baud
    @light = LightLink.new(**way)
  end

  # The messages that come out when +message+ goes in.
  def deliver(message)
    demodulator = OOK::Demodulator.new(baud: @baud)
    decoder = HDLC::Decoder.new
    messages = []
    @bits = HDLC::Encoder.new.encode(message)
    @got = ""
    @light.show(OOK::Modulator.new(baud: @baud).modulate(@bits)) do |blinks|
      bits = demodulator.demodulate(blinks)
      @got << bits
      messages += decoder.decode(bits)
    end
    messages
  end
end

# Morse over a LightLink.
class MorseLight
  def initialize(wpm:, **way)
    @wpm = wpm
    @light = LightLink.new(**way)
  end

  # The text that comes out when +text+ goes in.
  def deliver(text)
    decoder = Morse::Decoder.new(wpm: @wpm)
    out = ""
    @light.show(Morse::Encoder.new(wpm: @wpm).encode(text)) { |blinks| out << decoder.decode(blinks) }
    out
  end
end
