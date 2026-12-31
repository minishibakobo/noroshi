# Times the receiving side for one second of sound, in pieces of 512 samples: receive.rb BUILD
def fastest(times)
  best = nil
  times.times do
    start = Time.now.to_f
    yield
    took = Time.now.to_f - start
    best = took if best.nil? || took < best
  end
  (best * 1_000_000).to_i
end

bits = HDLC::Encoder.new.encode("x" * 16).byteslice(0, 100)
pcm = FSK::Modulator.new(sample_rate: 8000, baud: 100).modulate(bits)
demodulator = FSK::Demodulator.new(sample_rate: 8000, baud: 100)
fsk = fastest(50) do
  at = 0
  while at < pcm.bytesize
    demodulator.demodulate(pcm.byteslice(at, 1024))
    at += 1024
  end
end
decoder = HDLC::Decoder.new
hdlc = fastest(50) { decoder.decode(bits) }
puts "#{ARGV[0]}: a second of sound takes #{fsk} us in FSK::Demodulator and #{hdlc} us in HDLC::Decoder"
