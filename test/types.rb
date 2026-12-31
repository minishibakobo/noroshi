# Checks the signatures in sig/ against the Ruby of the gems, on CRuby:
# - the inline types of a kernel, which spinel compiles it by, are those of its signature;
# - each argument and each result of every method in sig/ has its type while the gems run, as
#   rbs/test sees it. A method that no call here reaches is an error;
# - every method of the gems is in sig/.
require "stringio"

ROOT = File.expand_path("..", __dir__)
GEMS = %w[hdlc fsk wav ook morse light nrzi ax25 ish zmodem convolutional_code reed_solomon fragment sequence qr qr_image t4
          bit_sim sound_sim light_sim fm_sim picture_sim].freeze
KERNELS = { "hdlc" => "HDLCKernel", "fsk" => "FSKKernel", "ook" => "OOKKernel", "morse" => "MorseKernel",
            "light" => "LightKernel", "nrzi" => "NRZIKernel", "ax25" => "AX25Kernel",
            "ish" => "IshKernel", "zmodem" => "ZmodemKernel",
            "convolutional_code" => "ConvolutionalCodeKernel", "reed_solomon" => "ReedSolomonKernel",
            "qr" => "QRKernel", "t4" => "T4Kernel" }.freeze
ENV["RBS_TEST_TARGET"] = "HDLC,HDLC::*,HDLCKernel,FSK,FSK::*,FSKKernel,WAV,WAV::*,OOK,OOK::*,OOKKernel,Morse,Morse::*,MorseKernel," \
                         "Light,Light::*,LightKernel,BitSim,BitSim::*,SoundSim,SoundSim::*,LightSim,LightSim::*," \
                         "NRZI,NRZI::*,NRZIKernel,AX25,AX25::*,AX25Kernel,FMSim,FMSim::*,Ish,Ish::*,IshKernel,Zmodem,Zmodem::*,ZmodemKernel," \
                         "ConvolutionalCode,ConvolutionalCode::*,ConvolutionalCodeKernel,ReedSolomon,ReedSolomon::*,ReedSolomonKernel," \
                         "Fragment,Fragment::*,Sequence,Sequence::*,QR,QR::*,QRKernel,QRImage,QRImage::*,PictureSim,PictureSim::*,T4,T4::*,T4Kernel"
ENV["RBS_TEST_OPT"] = GEMS.map { |name| "-I #{ROOT}/picoruby-#{name}/sig" }.join(" ")
ENV["RBS_TEST_LOGLEVEL"] = "error"
require "rbs/test/setup"

CALLED = Hash.new { |calls, name| calls[name] = 0 }

# Counts what rbs/test checks.
module Counted
  def call(receiver, trace)
    super.tap { CALLED["#{kind == :singleton ? receiver.name : self_class.name}#{format_method_name(trace.method_name)}"] += 1 }
  end
end
RBS::Test::Tester::MethodCallTester.prepend(Counted)

# In place of src/qr_image.c, which is for PicoRuby: finds nothing but the picture that has one place for
# each dot. The tests of the gem see what the C returns.
FINDER = <<~RUBY
  def find(picture) = [picture.tr("\\xFF\\0".b, "\\0\\1")]
  private def open(width, height) = nil
RUBY
GEMS.each do |name|
  Dir["#{ROOT}/picoruby-#{name}/mrblib/*.rb"].sort.each do |file|
    name == "qr_image" ? eval(File.read(file).sub(/^  class Finder$/) { "#{$&}\n#{FINDER}" }) : load(file)
  end
end

environment = RBS::Environment.new
GEMS.each do |name|
  Dir["#{ROOT}/picoruby-#{name}/sig/*.rbs"].each do |file|
    environment.add_signature(buffer: (buffer = RBS::Buffer.new(name: file, content: File.read(file))), directives: [],
                              decls: RBS::Parser.parse_signature(buffer)[2])
  end
end
aliases = {}
methods = {}
walk = lambda do |declarations, path|
  declarations.each do |declaration|
    case declaration
    when RBS::AST::Declarations::Module, RBS::AST::Declarations::Class
      walk.(declaration.members, [*path, declaration.name.name])
    when RBS::AST::Declarations::TypeAlias
      aliases["#{path.join('::')}::#{declaration.name.name}"] = aliases[declaration.name.name.to_s] = declaration.type.to_s
    when RBS::AST::Members::MethodDefinition
      methods["#{path.join('::')}#{declaration.kind == :singleton ? '.' : '#'}#{declaration.name}"] =
        declaration.overloads.map { |overload| overload.method_type.to_s }.join(" | ")
    when RBS::AST::Members::AttrReader
      methods["#{path.join('::')}##{declaration.name}"] = "() -> #{declaration.type}"
    end
  end
end
environment.signatures.each_value { |_, declarations| walk.(declarations, []) }

failed = []

# The types of +type+ alone: without the names of the parameters and with String for its aliases.
plain = lambda do |type|
  parsed = RBS::Parser.parse_method_type(type)
  parameters = parsed.type.required_positionals.map { |parameter| parameter.type.to_s }
  [*parameters, parsed.type.return_type.to_s].map { |name| aliases.fetch(name, name) }
end
KERNELS.each do |name, kernel|
  source = File.read("#{ROOT}/picoruby-#{name}/mrblib/#{name}_kernel.rb")
  inline = source.scan(/^  #: (.+)\n  def self\.([\w?]+)/).to_h { |type, method| ["#{kernel}.#{method}", type] }
  declared = methods.select { |method, _| method.start_with?("#{kernel}.") }
  failed << "#{name}: inline types of #{inline.keys} and signatures of #{declared.keys}" if inline.keys.sort != declared.keys.sort
  declared.each { |method, type| failed << "#{method}: #{inline[method]} inline, #{type} in sig" if inline[method] && plain.(inline[method]) != plain.(type) }
end

message = "hello".b
bits = HDLC::Encoder.new(head: 2, tail: 1).encode(message) + HDLC::Encoder.new.encode(message)
modulator = FSK::Modulator.new(sample_rate: 8000, baud: 100)
FSK::Modulator.new(sample_rate: 16000, baud: 1200, mark: 1300, space: 2100, amplitude: 9000).modulate(bits)
pcm = modulator.modulate(bits)

file = StringIO.new("".b)
writer = WAV::Writer.new(file, sample_rate: 8000)
writer.write(pcm)
writer.close
file.rewind

reader = WAV::Reader.new(file)
demodulator = FSK::Demodulator.new(sample_rate: reader.sample_rate, baud: 100)
FSK::Demodulator.new(sample_rate: 8000, baud: 100, mark: 1650, space: 1850, squelch: 20).demodulate(pcm.byteslice(0, 101))
decoder = HDLC::Decoder.new
repairing = HDLC::Decoder.new(max_size: 5, repair: true)
wrong = bits.dup
wrong.setbyte(17, 1 - wrong.getbyte(17))
failed << "one wrong bit is not put right" if repairing.decode(wrong)[0] != message || repairing.repaired != 1
messages = []
while part = reader.read(333)
  demodulator.carrier?
  messages += decoder.decode(demodulator.demodulate(part))
end
decoder.dropped
failed << "read #{messages.inspect}" if messages != [message, message]

light = OOK::Modulator.new(baud: 100).modulate(bits)
OOK::Demodulator.new(baud: 100, max_run: 5)
read = OOK::Demodulator.new(baud: 100).demodulate(light)
failed << "read #{read.inspect} from the light" if read != bits

light = Morse::Encoder.new(wpm: 20).encode("sos")
text = Morse::Decoder.new(wpm: 20).decode(light)
failed << "read #{text.inspect} from the light" if text != "SOS"

levels = NRZI::Encoder.new.encode(bits)
failed << "NRZI gives other bits" if NRZI::Decoder.new.decode(levels) != bits
frame = AX25::Decoder.new.decode(AX25::Encoder.new(source: "N0CALL-1", destination: "NOROSI", path: ["WIDE1-1"]).encode("hello"))
failed << "read #{frame.inspect}" if [frame.source, frame.destination, frame.path, frame.info] != ["N0CALL-1", "NOROSI", ["WIDE1-1"], "hello"]
FMSim::Path.new(sample_rate: 24_000, seed: 2, cn: 20, offset: 100, cut_ms: 1, around_ms: 1, deviation: 3000, limit: 5000,
                pre_emphasis: true, de_emphasis: true).pass("\x10\x10" * 100)

lines = Ish::Encoder.new(name: "a.txt").encode("hello" * 30).lines
ish = Ish::Decoder.new
data = ish.decode(lines.join)
failed << "read #{data.inspect} from the lines" if data != "hello" * 30 || !ish.complete? || ish.failed? || ish.name != "a.txt" || ish.size != 150
[:jis8, :sjis].each do |form|
  ish = Ish::Decoder.new
  encoder = Ish::Encoder.new(name: "a", form: form, size: 150)
  data = ish.decode(encoder.encode("hello" * 10) + encoder.encode("hello" * 20))
  failed << "read #{data.inspect} from the lines of #{form}" if data != "hello" * 30
end
# with two lines lost
ish = Ish::Decoder.new
data = ish.decode((lines[0, 4] + lines[6, 9]).join) + ish.finish
failed << "read #{data.inspect} from fewer lines" if data != "hello" * 30

coded = ConvolutionalCode::Encoder.new(constraint: 7, polynomials: [0o171, 0o133]).encode(bits)
coded.setbyte(100, 1 - coded.getbyte(100))
code = ConvolutionalCode::Decoder.new(constraint: 7, polynomials: [0o171, 0o133], skip: 0)
got = code.decode(coded) + code.finish
failed << "the convolutional code gives other bits" if got != bits + "\0" * 6
word = ReedSolomon::Encoder.new(data: 4, check: 3, polynomial: 0x11D, first_root: 1).encode("abcdefgh")
[0, 3, 4].each { |place| word.setbyte(place, 0) }
got = ReedSolomon::Decoder.new(data: 4, check: 3, polynomial: 0x11D, first_root: 1).decode(word, [0])
failed << "Reed and Solomon read #{got.inspect}" if got != "abcdefgh"
pieces = Fragment::Splitter.new(size: 3).split("abcdefgh")
joiner = Fragment::Joiner.new
failed << "the joiner lost something" if joiner.join(pieces[0]) || joiner.missing != [1, 2] || joiner.incomplete != "abc" + "\0" * 6 || joiner.lost.size != 6
got = [pieces[2], pieces[1]].map { |piece| joiner.join(piece) }
failed << "joined #{got.inspect}" if got != [nil, "abcdefgh"]

numbers = Sequence::Encoder.new(session: 300)
sent = Array.new(3) { |i| numbers.encode(i.to_s) }
decoder = Sequence::Decoder.new(window: 10)
got = [sent[0], sent[0], sent[2]].map { |bytes| decoder.decode(bytes) }
failed << "numbered #{got.inspect}" if got != ["0", nil, "2"] || decoder.missing != [1] || decoder.number != 2 || decoder.seen?(sent[1])

code = QR::Encoder.new(version: 7, correction: :low, margin: 1)
QR::Encoder.new(version: 1).capacity
dots = code.encode("hello")
encoder = T4::Encoder.new(width: code.side)
page = T4::Decoder.new(width: code.side)
rows = page.decode(encoder.encode(dots) + encoder.finish)
failed << "read another code" if QR::Decoder.new(margin: 1).decode(dots) != "hello"
wrong = code.encode("hello")
60.times { |i| wrong.setbyte(1000 + i, 1) }
failed << "a damaged code is not put right" if QR::Decoder.new(margin: 1).decode(wrong) != "hello"
white = dots.tr("\0\1", "\xFF\0".b)
seen = PictureSim::Camera.new(width: 60, height: 60, size: 90, turn: 200, tilt: 10, sideways: true, x: 1, y: 1, blur: 1, black: 10,
                              white: 200, around: 90, shade: 10, noise: 3, seed: 2).take(white, width: code.side)
failed << "a camera saw #{seen.bytesize} places" if seen.bytesize != 3600
failed << "found another code" if QRImage::Finder.new(width: code.side, height: code.side).find(white) != [dots]
failed << "a picture changed" if rows.join != dots || page.damaged != 0 || !page.finished?

# a file by ZMODEM, one that is not wanted, and silence
[true, false].each do |wanted|
  sender = Zmodem::Sender.new(name: "a.txt", size: 5, timeout: 1000, tries: 3)
  receiver = Zmodem::Receiver.new(timeout: 1000, tries: 3)
  data = ""
  8.times do |now|
    sender.give("hello") if sender.wanted
    sent = sender.transmit
    # the first word arrives wrong
    sent = "**\x18B0x" + sent if now == 0
    receiver.receive(sent, now)
    wanted ? receiver.accept : receiver.skip if receiver.offered?
    data << receiver.data
    sender.receive(receiver.transmit, now)
  end
  failed << "ZMODEM ended as #{[data, sender, receiver].inspect}" unless sender.finished? && receiver.finished? && sender.skipped? != wanted &&
                                                                        receiver.complete? == wanted && data == (wanted ? "hello" : "") && !sender.failed?
  failed << "ZMODEM told #{receiver.name}" if receiver.name != "a.txt" || receiver.size != 5 || receiver.position != data.bytesize
end
silent = Zmodem::Sender.new(name: "a.txt", size: 5, timeout: 10)
[0, 10].each { |now| silent.receive("", now) }
silent.receive("**\x18B0x" + ZmodemKernel.header(2, 0, false, false) + ZmodemKernel.data("a", 107, false, false), 11)
lost = Zmodem::Receiver.new
lost.receive(ZmodemKernel.header(4, 0, false, false) + ZmodemKernel.data("a\0", 107, false, false), 0)
lost.accept
lost.receive(ZmodemKernel.header(10, 5, false, false), 0)

path = BitSim::Path.new(flip: 10, drop: 10, extra: 10, seed: 2)
path.pass(bits)
path.flipped + path.dropped + path.added

path = SoundSim::Path.new(sample_rate: 8000, seed: 2, ppm: 100, gain: 90, clip: 11_000, lowpass: 3000, echo: 10,
                          echo_us: 20_000, gap_ms: 5, gap_every_ms: 1000, noise: 50)
failed << "a sound of #{pcm.bytesize} bytes arrives as nothing" if path.pass(pcm).bytesize < pcm.bytesize * 9 / 10

# an echo that leaves 2200 Hz weak
sound = SoundSim::Path.new(sample_rate: 8000, echo: 60, echo_us: 2500).pass(pcm)
got = HDLC::Decoder.new.decode(FSK::Demodulator.new(sample_rate: 8000, baud: 100).demodulate(sound))
failed << "read #{got.inspect} through an echo" if got != [message, message]

clock = LightSim::Clock.new(step: 100, ppm: 100, stall: 300, stall_every: 100_000, seed: 2)
led = LightSim::LED.new(clock: clock)
Light::Writer.new(led, clock: clock).write(light)
clock = LightSim::Clock.new(step: 100)
sensor = LightSim::Sensor.new(led.blinks, clock: clock, seed: 2, full: 4095, dark: 100, light: 900, rise: 100, fall: 200,
                              flicker: 100, flicker_hz: 120, lamp: 50, lamp_at: 500_000, noise: 5)
Light::Reader.new(sensor, clock: clock, interval: 1000, contrast: 100, memory: 1_000_000).read(10)
sensor = LightSim::Sensor.new(led.blinks, clock: clock = LightSim::Clock.new(step: 100))
text = Morse::Decoder.new(wpm: 20).decode(Light::Reader.new(sensor, clock: clock, interval: 1000).read(3000))
failed << "read #{text.inspect} from the LED" if text != "SOS"

[HDLC, HDLC::Encoder, HDLC::Decoder, HDLCKernel, FSK, FSK::Modulator, FSK::Demodulator, FSKKernel,
 WAV, WAV::Reader, WAV::Writer, OOK, OOK::Modulator, OOK::Demodulator, OOKKernel,
 Morse, Morse::Encoder, Morse::Decoder, MorseKernel,
 Light, Light::Writer, Light::Reader, LightKernel, BitSim, BitSim::Random, BitSim::Path, SoundSim, SoundSim::Random, SoundSim::Path,
 LightSim, LightSim::Random, LightSim::Clock, LightSim::LED, LightSim::Sensor,
 NRZI, NRZI::Encoder, NRZI::Decoder, NRZIKernel, AX25, AX25::Frame, AX25::Encoder, AX25::Decoder, AX25Kernel,
 ConvolutionalCode, ConvolutionalCode::Encoder, ConvolutionalCode::Decoder, ConvolutionalCodeKernel, ReedSolomon,
 ReedSolomon::Encoder, ReedSolomon::Decoder, ReedSolomonKernel, Fragment, Fragment::Splitter, Fragment::Joiner,
 Sequence, Sequence::Encoder, Sequence::Decoder,
 QR, QR::Encoder, QR::Decoder, QRKernel, QRImage, QRImage::Finder, PictureSim, PictureSim::Random, PictureSim::Camera, T4, T4::Encoder, T4::Decoder, T4Kernel,
 Ish, Ish::Encoder, Ish::Decoder, IshKernel, Zmodem, Zmodem::Side, Zmodem::Sender, Zmodem::Receiver, ZmodemKernel,
 FMSim, FMSim::Random, FMSim::Angle, FMSim::Path].each do |owner|
  names = owner.singleton_methods(false).map { |name| "#{owner}.#{name}" }
  names += (owner.instance_methods(false) + owner.private_instance_methods(false)).map { |name| "#{owner}##{name}" }
  # rbs/test adds two methods of its own beside each it checks
  names.reject! { |name| name.match?(/__with(out)?__/) }
  (names - methods.keys).each { |name| failed << "#{name} is not in sig" }
end

(methods.keys - CALLED.keys).each { |method| failed << "#{method} was never called" }
puts failed.empty? ? "ok  #{methods.size} methods in sig, #{CALLED.values.sum} calls checked" : failed.map { |line| "FAILED  #{line}" }
exit failed.empty?
