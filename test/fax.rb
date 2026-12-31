# Sends QR codes as pictures through bad ways and writes the dots that come out, for a program that
# reads QR codes: fax.rb DIR PART PARTS, after lib/noroshi.rb, protocols/ and links.rb in one
# file. A file is named by the row of the table, how often each row of dots was sent, and its number,
# and beside it with .txt what it is to say. Prints how many rows were damaged or lost.
COUNT = (ENV["COUNT"] || 20).to_i
WAYS = [
  ["悪条件なし", {}],
  ["雑音の実効値 6000（信号は8485）", { noise: 6000 }],
  ["雑音の実効値 8485", { noise: 8485 }],
  ["雑音の実効値 10000", { noise: 10_000 }],
  ["雑音の実効値 10000、黙る境目20", { noise: 10_000, squelch: 20 }],
  ["雑音の実効値 12000、黙る境目20", { noise: 12_000, squelch: 20 }],
  ["20ミリ秒の途切れ、平均1秒ごと", { gap_ms: 20, gap_every_ms: 1000 }],
  ["20ミリ秒の途切れ、平均0.3秒ごと", { gap_ms: 20, gap_every_ms: 300 }],
  ["0.5秒の途切れ、平均5秒ごと", { gap_ms: 500, gap_every_ms: 5000 }],
  ["時計の進み 1%", { ppm: 10_000 }],
  ["時計の進み 3%", { ppm: 30_000 }],
  ["時計の進み 5%", { ppm: 50_000 }]
].freeze
REPEATS = [1, 3, 5].freeze

dir = ARGV[0]
part = ARGV[1].to_i
parts = ARGV[2].to_i
protocol = Noroshi[:itodenwa_fax]
width = protocol.picture_settings[:width]
code = QR::Encoder.new(version: 3, correction: :medium)
WAYS.each_with_index do |(name, way), i|
  next if i % parts != part

  REPEATS.each do |repeat|
    link = PictureLink.new(protocol, repeat: repeat, **way)
    damaged = 0
    lost = 0
    seconds = 0
    COUNT.times do |n|
      text = "noroshi no. #{i}-#{repeat}-#{n} #{n * 7919}"
      dots = code.encode(text)
      seconds = link.seconds(dots)
      rows = link.deliver(dots)
      damaged += link.damaged
      lost += width * repeat - rows.size
      next if rows.empty?

      path = "#{dir}/#{i}-#{repeat}-#{n}"
      File.open(path, "wb") { |file| file.write(rows.join) }
      File.open("#{path}.txt", "wb") { |file| file.write(text) }
    end
    puts "#{i} | #{name} | #{repeat} | #{width * repeat * COUNT} | #{damaged} | #{lost} | #{seconds}"
  end
end
