# Calls the gems that carry data, except wav, light, sequence and qr_image, and prints sums of what
# comes out, to compare a board with a computer: the lines OUT and TEXT have to be the same. MEM and TIME are for the board.
require 'hdlc'
require 'fsk'
require 'ook'
require 'morse'
require 'nrzi'
require 'ax25'
require 'ish'
require 'zmodem'
require 'convolutional_code'
require 'reed_solomon'
require 'fragment'
require 'qr'
require 't4'

# length, sum of bytes mod 65521, and an order-dependent sum
def sum(name, bytes)
  s = 0
  t = 1
  i = 0
  n = bytes.bytesize
  while i < n
    b = bytes.getbyte(i)
    s = (s + b) % 65521
    t = (t * 31 + b) % 65521
    i += 1
  end
  puts "OUT #{name} len=#{n} sum=#{s} pos=#{t}"
end

$embedded = Object.const_defined?(:Machine) && Machine.respond_to?(:uptime_us)
def mem(label)
  return unless Object.const_defined?(:PicoRubyVM)
  GC.start
  puts "MEM #{label} #{PicoRubyVM.memory_statistics.inspect}"
end

def timed(name)
  GC.start
  t0 = $embedded ? Machine.uptime_us : 0
  r = yield
  t1 = $embedded ? Machine.uptime_us : 0
  puts "TIME #{name} us=#{t1 - t0}" if $embedded
  r
end

mem("start")

# hdlc
bits = HDLC::Encoder.new.encode("hello")
sum("hdlc.encode", bits)
dec = HDLC::Decoder.new
msgs = dec.decode(bits)
sum("hdlc.decode", msgs.join("|"))

# fsk 8000 Hz, 100 baud
pcm = FSK::Modulator.new(sample_rate: 8000, baud: 100).modulate(bits)
sum("fsk.modulate", pcm)
mem("before_fsk_demodulate")
got = timed("fsk.demodulate_hello") { FSK::Demodulator.new(sample_rate: 8000, baud: 100).demodulate(pcm) }
mem("after_fsk_demodulate")
sum("fsk.demodulate", got)
sum("fsk.hdlc.decode", HDLC::Decoder.new.decode(got).join("|"))
puts "TEXT fsk #{HDLC::Decoder.new.decode(got).inspect}"

# ook
blinks = OOK::Modulator.new(baud: 100).modulate(bits)
sum("ook.modulate", blinks)
ob = OOK::Demodulator.new(baud: 100).demodulate(blinks)
sum("ook.demodulate", ob)
sum("ook.hdlc.decode", HDLC::Decoder.new.decode(ob).join("|"))

# morse
m = Morse::Encoder.new(wpm: 20).encode("CQ DE N0CALL ")
sum("morse.encode", m)
md = Morse::Decoder.new(wpm: 20).decode(m)
sum("morse.decode", md)
puts "TEXT morse #{md.inspect}"

# nrzi
lv = NRZI::Encoder.new.encode(bits)
sum("nrzi.encode", lv)
sum("nrzi.decode", NRZI::Decoder.new.decode(lv))

# ax25
fr = AX25::Encoder.new(source: "N0CALL-1", destination: "CQ").encode("hello")
sum("ax25.encode", fr)
f = AX25::Decoder.new.decode(fr)
sum("ax25.decode", "#{f.source}>#{f.destination}:#{f.info}")

# ish
data = "noroshi " * 16
text = Ish::Encoder.new(name: "a.txt").encode(data)
sum("ish.encode", text)
id = Ish::Decoder.new
out = id.decode(text)
out = out + id.finish
sum("ish.decode", out)
puts "TEXT ish name=#{id.name} size=#{id.size} complete=#{id.complete?}"

# zmodem headers, and the ZFILE header and data that answer a receiver
zs = Zmodem::Sender.new(name: "a.txt", size: 5)
h1 = zs.transmit
sum("zmodem.ZRQINIT", h1)
zr = Zmodem::Receiver.new
h2 = zr.transmit
sum("zmodem.ZRINIT", h2)
zs.receive(h2, 0)
h3 = zs.transmit
sum("zmodem.ZFILE", h3)
zr.receive(h3, 0)
puts "TEXT zmodem offered=#{zr.offered?} name=#{zr.name} size=#{zr.size}"

# convolutional code
coded = ConvolutionalCode::Encoder.new.encode(bits)
sum("convolutional.encode", coded)
cd = ConvolutionalCode::Decoder.new
db = timed("convolutional.decode") { cd.decode(coded) + cd.finish }
sum("convolutional.decode", db)

# reed solomon, with 2 bytes lost
msg = "noroshi!" * 8
rs = ReedSolomon::Encoder.new(data: 8, check: 2).encode(msg)
sum("reed_solomon.encode", rs)
bad = rs + ""
bad.setbyte(3, 0)
bad.setbyte(11, 0)
rd = timed("reed_solomon.decode") { ReedSolomon::Decoder.new(data: 8, check: 2).decode(bad, [3, 11]) }
sum("reed_solomon.decode", rd || "")

# fragment
pieces = Fragment::Splitter.new(size: 16).split(msg)
sum("fragment.split", pieces.join)
jn = Fragment::Joiner.new
joined = nil
pieces.reverse.each { |p| joined = jn.join(p) || joined }
sum("fragment.join", joined || "")

# a QR code as rows of a fax
qr = QR::Encoder.new(version: 2)
dots = timed("qr.encode") { qr.encode("noroshi") }
sum("qr.encode", dots)
rows = T4::Encoder.new(width: qr.side)
code = rows.encode(dots) + rows.finish
sum("t4.encode", code)
page = T4::Decoder.new(width: qr.side)
sum("t4.decode", page.decode(code).join)
puts "TEXT t4 finished=#{page.finished?} damaged=#{page.damaged}"

# the other forms of ish, and a frame with a wrong bit
[:jis8, :sjis].each { |form| sum("ish.#{form}", Ish::Encoder.new(name: "a.txt", form: form).encode(data)) }
hurt = bits + ""
hurt.setbyte(50, 1 - hurt.getbyte(50))
puts "TEXT repair #{HDLC::Decoder.new(repair: true).decode(hurt).inspect}"

# one second of audio: 100 bits at 100 baud, 8000 samples of 16 bits
one = bits.byteslice(0, 100)
sec = FSK::Modulator.new(sample_rate: 8000, baud: 100).modulate(one)
sum("fsk.modulate_1s", sec)
mem("before_1s")
r = timed("fsk.demodulate_1s") { FSK::Demodulator.new(sample_rate: 8000, baud: 100).demodulate(sec) }
sum("fsk.demodulate_1s", r)
timed("fsk.modulate_1s") { FSK::Modulator.new(sample_rate: 8000, baud: 100).modulate(one) }
r = timed("fsk.demodulate_1s_again") { FSK::Demodulator.new(sample_rate: 8000, baud: 100).demodulate(sec) }
timed("empty") { nil }
timed("loop_100000") { i = 0; while i < 100000; i += 1; end }
mem("end")
puts "DONE"
