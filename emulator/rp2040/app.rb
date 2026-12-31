# The whole Ruby side of the firmware. HW is defined in main.c.
def bit_text(bits)
  out = String.new
  i = 0
  while i < bits.bytesize
    out << (bits.getbyte(i) == 1 ? "1" : "0")
    i += 1
  end
  out
end

def hdlc_bits
  HW.puts "BITS #{bit_text(HDLC::Encoder.new.encode("hello"))}"
end

def loop_hdlc
  got = HDLC::Decoder.new.decode(HDLC::Encoder.new.encode("hello"))
  HW.puts "LOOP hdlc #{got.inspect}"
end

def loop_ook
  blinks = OOK::Modulator.new(baud: 100).modulate(HDLC::Encoder.new.encode("hello"))
  bits = OOK::Demodulator.new(baud: 100).demodulate(blinks)
  HW.puts "LOOP hdlc+ook blinks=#{blinks.bytesize / 4} #{HDLC::Decoder.new.decode(bits).inspect}"
end

def loop_morse
  blinks = Morse::Encoder.new(wpm: 20).encode("HELLO")
  text = Morse::Decoder.new(wpm: 20).decode(blinks)
  HW.puts "LOOP morse blinks=#{blinks.bytesize / 4} #{text.inspect}"
end

def loop_fsk
  t0 = HW.ticks_us
  pcm = FSK::Modulator.new(sample_rate: 8000, baud: 100).modulate(HDLC::Encoder.new.encode("hello"))
  t1 = HW.ticks_us
  demodulator = FSK::Demodulator.new(sample_rate: 8000, baud: 100)
  decoder = HDLC::Decoder.new
  got = []
  at = 0
  while at < pcm.bytesize
    got += decoder.decode(demodulator.demodulate(pcm.byteslice(at, 512)))
    at += 512
  end
  t2 = HW.ticks_us
  HW.puts "LOOP hdlc+fsk pcm=#{pcm.bytesize} modulate_us=#{t1 - t0} demodulate_us=#{t2 - t1} #{got.inspect}"
end

# The bits of HDLC go over the UART one in a byte, as the gem hands them.
def uart_tx
  bits = HDLC::Encoder.new.encode("hello")
  HW.uart_write(bits)
  HW.puts "SENT uart bytes=#{bits.bytesize}"
end

def uart_rx
  decoder = HDLC::Decoder.new
  total = 0
  from = HW.ticks_us
  HW.puts "LISTENING"
  while HW.ticks_us - from < 3_000_000
    bits = HW.uart_read
    next if bits.bytesize == 0

    total += bits.bytesize
    decoder.decode(bits).each do |message|
      HW.puts "RECEIVED uart bytes=#{total} dropped=#{decoder.dropped} #{message.inspect}"
      return
    end
  end
  HW.puts "TIMEOUT uart bytes=#{total} dropped=#{decoder.dropped}"
end

def ook_tx
  blinks = OOK::Modulator.new(baud: 100).modulate(HDLC::Encoder.new.encode("hello"))
  HW.show(blinks)
  HW.puts "SENT ook words=#{blinks.bytesize / 4}"
end

def ook_rx
  demodulator = OOK::Demodulator.new(baud: 100)
  decoder = HDLC::Decoder.new
  words = 0
  HW.listen
  from = HW.ticks_us
  HW.puts "LISTENING"
  while HW.ticks_us - from < 4_000_000
    HW.sleep_ms(50)
    blinks = HW.blinks
    words += blinks.bytesize / 4
    decoder.decode(demodulator.demodulate(blinks)).each do |message|
      HW.puts "RECEIVED ook words=#{words} dropped=#{decoder.dropped} edges=#{HW.edges} #{message.inspect}"
      return
    end
  end
  HW.puts "TIMEOUT ook words=#{words} edges=#{HW.edges} dropped=#{decoder.dropped}"
end

def morse_tx
  blinks = Morse::Encoder.new(wpm: 20).encode("HELLO WORLD")
  HW.show(blinks)
  HW.puts "SENT morse words=#{blinks.bytesize / 4}"
end

def morse_rx
  decoder = Morse::Decoder.new(wpm: 20)
  text = String.new
  HW.listen
  from = HW.ticks_us
  quiet = 0
  HW.puts "LISTENING"
  while HW.ticks_us - from < 12_000_000
    HW.sleep_ms(50)
    part = decoder.decode(HW.blinks)
    text << part
    quiet = part.bytesize == 0 && HW.edges > 0 ? quiet + 1 : 0
    break if quiet > 40
  end
  HW.puts "RECEIVED morse edges=#{HW.edges} #{text.inspect}"
end
