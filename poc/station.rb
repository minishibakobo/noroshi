# One side of the proof of concept, a process of its own: station.rb KIND NAME PEER DIR [KEY=NUMBER]...
# It follows app.rb in one file and joins it to the stand-ins. The two processes share the directory
# DIR only, and in it what a speaker or an LED gave: NAME.wav or NAME.blinks. Each one hears or sees
# the other's file through the bad way that the settings name. $TEXT is what this side sends, or
# nothing if it waits for the other one. With oneway=1 nobody answers. $CALL is the call sign of this side.
kind, name, peer, dir, *settings = ARGV
way = {}
settings.each do |setting|
  key, value = setting.split("=")
  way[key.to_sym] = value.to_i
end
seed = way.delete(:seed) || 1
errors = {}
[:flip, :drop, :extra].each { |key| errors[key] = way.delete(key) || 0 }

# Lets a file appear under its name when it is whole.
def publish(path)
  File.rename("#{path}.part", path)
end

# Waits for the file that the other process publishes.
def wait_for(path)
  start = Machine.uptime_us
  until File.exist?(path)
    raise "nothing at #{path}" if Machine.uptime_us - start > 60_000_000

    sleep 0.01
  end
  File.open(path, "rb") { |file| file.read || "" }
end

# A demodulator whose bits have errors.
class WithErrors
  def initialize(demodulator, path)
    @demodulator = demodulator
    @path = path
  end

  def demodulate(part)
    @path.pass(@demodulator.demodulate(part))
  end
end

# Makes its receiver when the first piece is asked for, for until then there is nothing to hear.
class Later
  def initialize(&input)
    @make = input
    @input = nil
  end

  def read(size)
    @input ||= @make.call
    @input.read(size)
  end
end

oneway = way.delete(:oneway) == 1
bits = BitSim::Path.new(**errors, seed: seed)
if kind != "light" && kind != "morse"
  # a TXDELAY in ms, of which a flag at 1200 bps takes 20 / 3
  delay = (way.delete(:txdelay) || 300) * 3 / 20
  rate = kind == "radio" ? 24_000 : 8000
  air = kind == "radio" ? FMSim::Path : SoundSim::Path
  file = File.open("#{dir}/#{name}.wav.part", "wb")
  speaker = WAV::Writer.new(file, sample_rate: rate)
  # a transmitter is off without a message, and FMSim adds the noise of that
  quiet = kind == "radio" ? "" : "\0" * (rate / 2)
  speaker.write(quiet)
  close = lambda do
    speaker.write(quiet)
    speaker.close
    file.close
    publish("#{dir}/#{name}.wav")
  end
  microphone = Later.new do
    wait_for("#{dir}/#{peer}.wav")
    spoken = File.open("#{dir}/#{peer}.wav", "rb") { |f| WAV::Reader.new(f).read(10_000_000) }
    heard = "#{dir}/#{name}-heard.wav"
    File.open(heard, "wb") do |f|
      wav = WAV::Writer.new(f, sample_rate: rate)
      wav.write(air.new(sample_rate: rate, seed: seed, **way).pass(spoken))
      wav.close
    end
    WAV::Reader.new(File.open(heard, "rb"))
  end
  baud = { "radio" => 1200, "picture" => 300 }[kind] || 100
  modulator = FSK::Modulator.new(sample_rate: rate, baud: baud)
  # in noise that the codes make up for, a receiver is not to fall silent
  squelch = kind == "protected" ? 20 : 35
  demodulator = WithErrors.new(FSK::Demodulator.new(sample_rate: rate, baud: baud, squelch: squelch), bits)
  if kind == "radio"
    sender = PacketSender.new(speaker, modulator, source: ENV["CALL"], destination: "NOROSI", delay: delay)
    receiver = PacketReceiver.new(microphone, demodulator, piece: 512)
  elsif kind == "protected"
    sender = ProtectedSender.new(speaker, modulator)
    receiver = ProtectedReceiver.new(microphone, demodulator, piece: 512)
  elsif kind == "picture"
    sender = PictureSender.new(speaker, modulator)
    receiver = PictureReceiver.new(microphone, demodulator, piece: 512)
  else
    sender = DataSender.new(speaker, modulator)
    receiver = DataReceiver.new(microphone, demodulator, piece: 512)
  end
else
  clock = LightSim::Clock.new(step: 100, ppm: way.delete(:ppm) || 0)
  stall = way.delete(:stall) || 0
  led = LightSim::LED.new(clock: clock)
  clock.uptime_us while clock.time < 200_000
  writer = Light::Writer.new(led, clock: clock)
  close = lambda do
    File.open("#{dir}/#{name}.blinks.part", "wb") { |f| f.write(led.blinks) }
    publish("#{dir}/#{name}.blinks")
  end
  reader = Later.new do
    blinks = wait_for("#{dir}/#{peer}.blinks")
    clock = LightSim::Clock.new(step: 100, stall: stall, seed: seed)
    Light::Reader.new(LightSim::Sensor.new(blinks, clock: clock, seed: seed, **way), clock: clock, interval: 1000)
  end
  if kind == "light"
    sender = DataSender.new(writer, OOK::Modulator.new(baud: 100))
    receiver = DataReceiver.new(reader, WithErrors.new(OOK::Demodulator.new(baud: 100), bits), piece: 50)
  else
    sender = MorseSender.new(writer, Morse::Encoder.new(wpm: 20))
    receiver = MorseReceiver.new(reader, Morse::Decoder.new(wpm: 20), piece: 50)
  end
end

# What one side sends ends, for the stand-ins, with the turn of the other.
class Turn
  def initialize(sender, close)
    @sender = sender
    @close = close
  end

  def transmit(text)
    @sender.transmit(text)
    @close.call
    @close = nil
  end

  # Gives the other side silence if nothing was sent.
  def over
    @close.call if @close
  end
end

turn = Turn.new(sender, close)
if oneway
  got = ENV["TEXT"] ? (tell(turn, ENV["TEXT"]); nil) : listen(receiver)
else
  got = ENV["TEXT"] ? ask(turn, receiver, ENV["TEXT"]) : answer(turn, receiver)
end
turn.over
puts "   #{name.upcase}に届かなかった枠   #{receiver.lost.size}個" if kind == "protected" && receiver.lost
puts "   #{name.upcase}で乱れた行         #{receiver.damaged}行" if kind == "picture" && got
File.open("#{dir}/#{name}.#{kind == 'picture' ? 'pbm' : 'got'}", "wb") { |f| f.write(got) } if got
if kind == "radio" && got
  frame = receiver.frame
  File.open("#{dir}/#{name}.from", "wb") { |f| f.write("#{frame.source} -> #{frame.destination}") }
end
