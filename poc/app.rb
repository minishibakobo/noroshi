# The program of one side. It names no pin and no stand-in: what it speaks and listens with comes
# from outside, so it is the same on a board.
#
#   led = Light::Writer.new(GPIO.new(5, GPIO::OUT), clock: Machine)
#   sensor = Light::Reader.new(ADC.new(8), clock: Machine, interval: 1000)
#   ask(DataSender.new(led, OOK::Modulator.new(baud: 100)),
#       DataReceiver.new(sensor, OOK::Demodulator.new(baud: 100), piece: 50), "hello")
#
# The pins are only an example. For sound, I2S has the write that a sender needs. PicoRuby has no
# microphone yet: it has to have the read of WAV::Reader.

# Sends messages as HDLC frames through +modulator+ to +output+.
class DataSender
  def initialize(output, modulator)
    @output = output
    @modulator = modulator
    @encoder = HDLC::Encoder.new
  end

  def transmit(message)
    @output.write(@modulator.modulate(@encoder.encode(message)))
  end
end

# Receives what a DataSender sent, from +input+ in pieces of +piece+ samples or readings.
class DataReceiver
  def initialize(input, demodulator, piece:)
    @input = input
    @demodulator = demodulator
    @piece = piece
    @decoder = HDLC::Decoder.new
  end

  # The next message, or nil if none comes in +tries+ pieces.
  def receive(tries)
    tries.times do
      part = @input.read(@piece)
      return nil if part.nil?

      message = @decoder.decode(@demodulator.demodulate(part))[0]
      return message if message
    end
    nil
  end
end

# Sends documents that may lose bits here and there and whole frames: +data+ equal parts of a document
# and +check+ more of Reed and Solomon, each in a frame, and a convolutional code over all of them.
class ProtectedSender
  DATA = 8
  CHECK = 2

  def initialize(output, modulator)
    @output = output
    @modulator = modulator
    @recovery = ReedSolomon::Encoder.new(data: DATA, check: CHECK)
    @frames = HDLC::Encoder.new
    @code = ConvolutionalCode::Encoder.new
  end

  def transmit(message)
    # its size goes in front, and 0s after it until it can be cut into equal parts
    bytes = "\0\0" + message
    bytes.setbyte(0, message.bytesize >> 8)
    bytes.setbyte(1, message.bytesize & 255)
    bytes << "\0" while bytes.bytesize % DATA != 0
    pieces = Fragment::Splitter.new(size: bytes.bytesize / DATA).split(@recovery.encode(bytes))
    @output.write(@modulator.modulate(@code.encode(pieces.map { |piece| @frames.encode(piece) }.join)))
  end
end

# Receives what a ProtectedSender sent.
class ProtectedReceiver
  # The frames of the last message that did not come.
  attr_reader :lost

  def initialize(input, demodulator, piece:)
    @input = input
    @demodulator = demodulator
    @piece = piece
    # which bit is the first of two is not known, so both are tried, and the check value of HDLC tells
    @codes = [0, 1].map { |skip| ConvolutionalCode::Decoder.new(skip: skip) }
    @frames = [HDLC::Decoder.new, HDLC::Decoder.new]
    @joiner = Fragment::Joiner.new
    @recovery = ReedSolomon::Decoder.new(data: ProtectedSender::DATA, check: ProtectedSender::CHECK)
  end

  # The next message, or nil if none comes in +tries+ pieces.
  def receive(tries)
    tries.times do
      part = @input.read(@piece)
      bits = part ? @demodulator.demodulate(part) : ""
      2.times do |i|
        # without a sound the last bits are still in the decoder
        decoded = part ? @codes[i].decode(bits) : @codes[i].finish
        @frames[i].decode(decoded).each { |frame| @joiner.join(frame) }
      end
      # it waits for all frames as long as there is sound
      next if part && (@joiner.missing.size > 0 || @joiner.incomplete == "")

      return message
    end
    nil
  end

  private

  def message
    @lost = @joiner.missing
    bytes = @joiner.incomplete
    return nil if bytes == "" || @lost.size > ProtectedSender::CHECK

    bytes = @recovery.decode(bytes, @joiner.lost)
    bytes && bytes.byteslice(2, bytes.getbyte(0) * 256 + bytes.getbyte(1))
  end
end

# Sends messages as packet radio does: AX.25 frames from the call sign +source+, with +delay+ flags
# before each for the transmitter to be ready.
class PacketSender
  def initialize(output, modulator, source:, destination:, delay:)
    @output = output
    @modulator = modulator
    @packets = AX25::Encoder.new(source: source, destination: destination)
    @frames = HDLC::Encoder.new(head: delay, tail: 3)
    @line = NRZI::Encoder.new
  end

  def transmit(message)
    @output.write(@modulator.modulate(@line.encode(@frames.encode(@packets.encode(message)))))
  end
end

# Receives what a PacketSender or another station sent.
class PacketReceiver
  # The last frame: from whom, to whom and through which repeaters.
  attr_reader :frame

  def initialize(input, demodulator, piece:)
    @input = input
    @demodulator = demodulator
    @piece = piece
    @line = NRZI::Decoder.new
    # 10 addresses, 2 bytes and 256 of information
    @frames = HDLC::Decoder.new(max_size: 328)
    @packets = AX25::Decoder.new
  end

  # The next message, or nil if none comes in +tries+ pieces.
  def receive(tries)
    tries.times do
      part = @input.read(@piece)
      return nil if part.nil?

      @frames.decode(@line.decode(@demodulator.demodulate(part))).each do |bytes|
        @frame = @packets.decode(bytes)
        return @frame.info if @frame
      end
    end
    nil
  end
end

# Sends texts in Morse code. A + ends each, as it does between radio amateurs.
class MorseSender
  def initialize(output, encoder)
    @output = output
    @encoder = encoder
  end

  def transmit(text)
    @output.write(@encoder.encode(text + "+"))
  end
end

# Receives what a MorseSender sent.
class MorseReceiver
  def initialize(input, decoder, piece:)
    @input = input
    @decoder = decoder
    @piece = piece
  end

  # The next text, or nil if none ends in +tries+ pieces.
  def receive(tries)
    text = ""
    tries.times do
      text << @decoder.decode(@input.read(@piece))
      return text.byteslice(0, text.bytesize - 1) if text.end_with?("+")
    end
    nil
  end
end

# Sends texts as pictures of QR codes: rows of dots as a fax sends them, each REPEAT times, so that one
# that is lost does not matter.
class PictureSender
  REPEAT = 3
  VERSION = 3

  # Dots of a row.
  def self.width = QR::Encoder.new(version: VERSION).side

  def initialize(output, modulator)
    @output = output
    @modulator = modulator
    @code = QR::Encoder.new(version: VERSION)
    @rows = T4::Encoder.new(width: @code.side)
  end

  def transmit(text)
    # the demodulator finds its time in what comes first
    @output.write(@modulator.modulate("\1\0" * 8))
    dots = @code.encode(text)
    @code.side.times do |i|
      @output.write(@modulator.modulate(@rows.encode(dots.byteslice(i * @code.side, @code.side) * REPEAT)))
    end
    @output.write(@modulator.modulate(@rows.finish))
  end
end

# Receives the rows that a PictureSender sent.
class PictureReceiver
  # The rows that were damaged.
  attr_reader :damaged

  def initialize(input, demodulator, piece:)
    @input = input
    @demodulator = demodulator
    @piece = piece
    @page = T4::Decoder.new(width: PictureSender.width)
  end

  # The picture as a file in the format PBM, or nil if no page ends in +tries+ pieces.
  def receive(tries)
    rows = []
    tries.times do
      part = @input.read(@piece)
      return nil if part.nil?

      rows += @page.decode(@demodulator.demodulate(part))
      next unless @page.finished?

      @damaged = @page.damaged
      # a dot as wide as it is high
      wide = PictureSender::REPEAT
      lines = rows.map { |row| row.bytes.map { |dot| (dot == 1 ? "1" : "0") * wide }.join + "\n" }
      return "P1\n#{PictureSender.width * wide} #{rows.size}\n" + lines.join
    end
    nil
  end
end

# Bytes that go out in numbered pieces, and once more those that did not arrive. A frame is a piece of
# Fragment, or what the other side asks for: the number of the message, two 0s, and the numbers of the
# pieces that are missing, or nothing after the 0s if none is.
class AskedAgain
  def initialize(bytes, size: 16)
    @pieces = Fragment::Splitter.new(size: size).split(bytes)
    @done = false
  end

  # All pieces.
  def all = @pieces

  # The pieces that +frame+ asks for, if it is about this message.
  def answer(frame)
    return [] if frame.bytesize < 3 || frame.getbyte(0) != @pieces[0].getbyte(0) || frame.getbyte(2) != 0

    numbers = frame.byteslice(3, frame.bytesize).bytes
    @done = true if numbers.empty?
    numbers.map { |number| @pieces[number] }.compact
  end

  # Whether the other side has all.
  def done? = @done
end

# The other side of AskedAgain.
class AsksAgain
  # The bytes, once none is missing.
  attr_reader :bytes

  def initialize
    @joiner = Fragment::Joiner.new
  end

  def take(frame)
    return if frame.bytesize < 4 || frame.getbyte(2) == 0

    @message = frame.byteslice(0, 1)
    whole = @joiner.join(frame)
    @bytes ||= whole
  end

  # The frame that asks for what is missing, or nil if nothing has come yet.
  def request
    return nil unless @message

    out = @message + "\0\0"
    @joiner.missing.each do |number|
      byte = "\0" * 1
      byte.setbyte(0, number)
      out << byte
    end
    out
  end
end

# When to speak on a way that others use too. Asked once in each slot of time, longer than it takes to
# hear that another has begun, go? says yes with +persist+ of 256 chances, and never while there is a
# carrier. So of several that wait for the same silence one mostly begins alone.
class ListenFirst
  def initialize(persist: 63, seed: 1)
    raise ArgumentError, "persist must be 1..256" if persist < 1 || persist > 256

    @persist = persist
    @random = seed
  end

  def go?(carrier)
    return false if carrier

    @random = (@random * 1103 + 12_345) % 1_048_573
    @random / 16 % 256 < @persist
  end
end

# How often a side listens before it gives up.
TRIES = 1000

# The side that only sends, and the one that only listens and returns what comes, or nil.
def tell(sender, text) = sender.transmit(text)

def listen(receiver) = receiver.receive(TRIES)

# The side that begins: sends +text+ and returns the answer, or nil.
def ask(sender, receiver, text)
  sender.transmit(text)
  receiver.receive(TRIES)
end

# The side that waits: answers the text that comes and returns it, or nil.
def answer(sender, receiver)
  text = receiver.receive(TRIES)
  sender.transmit("OK #{text}") if text
  text
end
