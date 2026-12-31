# How a document of 128 bytes gets through a bad way as 8 frames of 16, with the convolutional code,
# with 2 more frames of Reed and Solomon, with both and with none, as rows of a Markdown table.
# $COUNT documents take each way. Follows lib/noroshi.rb, protocols/ and links.rb in one file, and
# takes the rows to run as an argument: PART of PARTS.
#
# A row of the kind "why" tells instead why frames without a code did not arrive.
COUNT = (ENV["COUNT"] || 20).to_i
KINDS = [:itodenwa, :itodenwa_code, :itodenwa_recovery, :itodenwa_both].freeze
ROWS = []

def row(kind, name, &way)
  ROWS << [kind, name, way]
end

row(:bits, "誤りなし") { {} }
row(:bits, "反転 0.1%") { { flip: 10 } }
row(:bits, "反転 1%") { { flip: 100 } }
row(:bits, "反転 3%") { { flip: 300 } }
row(:bits, "反転 5%") { { flip: 500 } }
row(:bits, "欠け 0.1%") { { drop: 10 } }
row(:bits, "欠け 0.5%") { { drop: 50 } }
row(:bits, "2秒のでたらめが1か所") { { burst: 200 } }
row(:bits, "4秒のでたらめが1か所") { { burst: 400 } }
row(:bits, "2秒のでたらめが1か所と反転 1%") { { burst: 200, flip: 100 } }
row(:sound, "音: 雑音の実効値 14000（信号は8485）、黙る境目35") { { noise: 14_000, squelch: 35 } }
row(:sound, "音: 雑音の実効値 14000") { { noise: 14_000 } }
row(:sound, "音: 雑音の実効値 17000") { { noise: 17_000 } }
row(:sound, "音: 20ミリ秒の途切れ、平均1秒ごと") { { gap_ms: 20, gap_every_ms: 1000 } }
row(:sound, "音: 2秒の途切れ、平均20秒ごと") { { gap_ms: 2000, gap_every_ms: 20_000 } }
row(:light, "光: 雑音の実効値 200（LEDは1000）") { { noise: 200 } }
row(:light, "光: 6ミリ秒の停止、平均0.1秒ごと") { { stall: 6000 } }
row(:why, "音: 雑音の実効値 14000") { [:sound, { noise: 14_000 }] }
row(:why, "音: 20ミリ秒の途切れ、平均1秒ごと") { [:sound, { gap_ms: 20, gap_every_ms: 1000 }] }
row(:why, "音: 2秒の途切れ、平均5秒ごと") { [:sound, { gap_ms: 2000, gap_every_ms: 5000 }] }
row(:why, "音: 送信側の時計が4%進む") { [:sound, { ppm: 40_000 }] }
row(:why, "光: 雑音の実効値 200（LEDは1000）") { [:light, { noise: 200 }] }
row(:why, "光: 6ミリ秒の停止、平均0.1秒ごと") { [:light, { stall: 6000 }] }
row(:why, "光: 120Hzのちらつき 1500") { [:light, { flicker: 1500, flicker_hz: 120 }] }

part = ARGV[0].to_i
parts = ARGV[1].to_i
ROWS.each_with_index do |(kind, name, way), i|
  next if i % parts != part

  if kind == :why
    medium, settings = way.call
    link = medium == :sound ? SoundLink.new(Noroshi[:itodenwa], **settings) : DataLight.new(baud: 100, **settings)
    messages = Messages.new
    counts = Hash.new(0)
    (COUNT * 5).times do
      message = messages.next(16)
      counts[:arrived] += 1 if (fine = link.deliver(message) == [message])
      counts[BitErrors.kind(link.bits, link.got)] += 1 unless fine
    end
    puts "why | #{i} | #{name} | #{[:arrived, :one, :scattered, :burst, :slip, :gone].map { |what| counts[what] }.join(' | ')} |"
    next
  end

  count = kind == :bits ? COUNT * 5 : COUNT
  cells = KINDS.map do |protocol|
    link = DocumentLink.new(Noroshi[protocol], kind, **way.call)
    messages = Messages.new
    whole = 0
    wrong = 0
    count.times do
      document = messages.next(128)
      got = link.deliver(document)
      whole += 1 if got == document
      wrong += 1 if got && got != document
    end
    "#{whole * 100 / count}%#{" (誤 #{wrong})" if wrong > 0}"
  end
  puts "fec | #{i} | #{name} | #{cells.join(' | ')} |"
end
if part == 0
  seconds = KINDS.map { |protocol| DocumentLink.new(Noroshi[protocol], :bits).seconds("x" * 128) }
  puts "fec | 999 | 送る時間 | #{seconds.map { |time| "#{time}秒" }.join(' | ')} |"
end
