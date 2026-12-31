Noroshi.protocol :itodenwa do
  frame :hdlc, crc: :x25, head: 4, tail: 2
  modem :fsk, sample_rate: 8000, baud: 100, mark: 1200, space: 2200
  example "hello", wav: "hello.wav"
end
