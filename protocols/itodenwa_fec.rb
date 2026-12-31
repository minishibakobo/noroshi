# The string telephone with codes that correct errors. The convolutional code makes up for bits that
# change here and there, and takes twice the time. With recovery each document is 10 frames, of which
# any 8 are enough, and takes a quarter more.
Noroshi.protocol :itodenwa_code do
  frame :hdlc, crc: :x25, head: 4, tail: 2
  code :convolutional, constraint: 7, polynomials: [0o171, 0o133]
  modem :fsk, sample_rate: 8000, baud: 100, mark: 1200, space: 2200
end

Noroshi.protocol :itodenwa_recovery do
  recovery :reed_solomon, data: 8, check: 2
  frame :hdlc, crc: :x25, head: 4, tail: 2
  modem :fsk, sample_rate: 8000, baud: 100, mark: 1200, space: 2200
end

Noroshi.protocol :itodenwa_both do
  recovery :reed_solomon, data: 8, check: 2
  frame :hdlc, crc: :x25, head: 4, tail: 2
  code :convolutional, constraint: 7, polynomials: [0o171, 0o133]
  modem :fsk, sample_rate: 8000, baud: 100, mark: 1200, space: 2200
end
