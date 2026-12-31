# Packet radio at 1200 bps, as Dire Wolf and other TNCs speak it. 45 flags are 300 ms, the TXDELAY for a
# transmitter and a receiver to be ready.
Noroshi.amateur_radio :packet1200 do
  packet :ax25, destination: "NOROSI"
  frame :hdlc, crc: :x25, head: 45, tail: 3
  line :nrzi
  modem :fsk, sample_rate: 24_000, baud: 1200, mark: 1200, space: 2200
  example "hello", wav: "packet1200.wav", source: "N0CALL-1"
end
