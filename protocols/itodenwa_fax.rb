# A picture through the string telephone: rows of 37 dots, which is a QR code of version 3 with its
# margin. Each row is sent +repeat+ times, so that one that is lost does not matter.
Noroshi.protocol :itodenwa_fax do
  picture :t4, width: 37, repeat: 3
  modem :fsk, sample_rate: 8000, baud: 300, mark: 1200, space: 2200
end
