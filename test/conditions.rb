# How bad a way may get: the number of messages out of 20 that arrive, for each level of each
# trouble alone, as rows of a Markdown table. The number in brackets is the errors that were in 10000
# bits. Follows lib/noroshi.rb, protocols/ and links.rb in one
# file, and takes the rows to run as an argument: PART of PARTS.
COUNT = 20

def data(link)
  messages = Messages.new
  errors = BitErrors.new
  arrived = 0
  COUNT.times do
    message = messages.next(16)
    arrived += 1 if link.deliver(message) == [message]
    errors.add(link.bits, link.got)
  end
  "#{arrived}（#{errors.rate}）"
end

def morse(link)
  arrived = 0
  COUNT.times { arrived += 1 if link.deliver("CQ DE NOROSHI") == "CQ DE NOROSHI" }
  arrived
end

ROWS = []

def row(kind, name, levels, &way)
  ROWS << [kind, name, levels, way]
end

row(:sound, "雑音の実効値（信号は8485）", [6000, 8485, 12_000, 17_000]) { |v| { noise: v } }
row(:sound, "弱い信号（%、雑音の実効値300）", [10, 5, 3, 2]) { |v| { gain: v, noise: 300 } }
row(:sound, "音割れ（元の振幅の何%で頭打ち）", [50, 10, 1]) { |v| { clip: 120 * v } }
row(:sound, "高い音の弱まり（Hzから上、雑音の実効値1000）", [800, 400, 200, 50]) { |v| { lowpass: v, noise: 1000 } }
# 1200 Hz and 2200 Hz both come again in step after 5 ms, but after 2.5 ms 2200 Hz is upside down
# and after 1.25 ms 1200 Hz is
row(:sound, "2.5ミリ秒遅れの反響（%、2200Hzを打ち消す）", [40, 60, 80, 100]) { |v| { echo: v, echo_us: 2500 } }
row(:sound, "1.25ミリ秒遅れの反響（%、1200Hzを打ち消す）", [40, 60, 80, 100]) { |v| { echo: v, echo_us: 1250 } }
row(:sound, "50ミリ秒遅れの反響（%、どちらも強め合う）", [20, 40, 60, 80]) { |v| { echo: v, echo_us: 50_000 } }
row(:sound, "52.5ミリ秒遅れの反響（%、2200Hzを打ち消す）", [20, 40, 60, 80]) { |v| { echo: v, echo_us: 52_500 } }
row(:sound, "途切れの長さ（ミリ秒、平均1秒ごと）", [2, 5, 10, 20]) { |v| { gap_ms: v, gap_every_ms: 1000 } }
row(:sound, "送信側の時計の進み（ppm）", [100, 5000, 20_000, 50_000]) { |v| { ppm: v } }

row(:sound, "音割れ、800Hzからの弱まり、雑音1000に重ねた52.5ミリ秒の反響（%）", [10, 20, 30, 40]) do |v|
  { gain: 300, clip: 9000, lowpass: 800, noise: 1000, ppm: 100, echo: v, echo_us: 52_500 }
end

row(:radio, "搬送波と雑音の比（dB）", [14, 10, 8, 6]) { |v| { cn: v } }
row(:radio, "受信側の周波数のずれ（Hz、C/N 20dB）", [1500, 3500, 5000, 7000]) { |v| { offset: v, cn: 20 } }
row(:radio, "2200Hzでの周波数偏移（Hz、C/N 14dB）", [5000, 3000, 1500, 700]) { |v| { deviation: v, cn: 14 } }
row(:radio, "音の強調が片側だけ（1は送信側、2は受信側、3はどちらもなし、C/N 14dB）", [1, 2, 3]) do |v|
  { pre_emphasis: v == 1, de_emphasis: v == 2, cn: 14 }
end
row(:radio, "送信の頭の欠け（ミリ秒、TXDELAYは300ミリ秒）", [100, 250, 290, 310]) { |v| { cut_ms: v } }
row(:radio, "TXDELAY（ミリ秒、頭の欠けは200ミリ秒）", [100, 180, 220, 300]) { |v| { head: v * 3 / 20, cut_ms: 200 } }

light = lambda do |kind, intervals, stalls, slow|
  row(kind, "雑音の実効値（LEDの明るさは1000）", [30, 100, 150, 200]) { |v| { noise: v } }
  row(kind, "LEDの明るさ（雑音の実効値10）", [300, 150, 100, 50]) { |v| { light: v, noise: 10 } }
  row(kind, "100Hzのちらつき（LEDの明るさは1000）", [500, 1000, 1500, 2000]) { |v| { flicker: v } }
  row(kind, "120Hzのちらつき（LEDの明るさは1000）", [500, 1000, 1500, 2000]) { |v| { flicker: v, flicker_hz: 120 } }
  row(kind, "受光素子の立ち上がりと立ち下がり（マイクロ秒）", slow) { |v| { rise: v, fall: v } }
  row(kind, "立ち下がりだけの遅れ（マイクロ秒）", slow) { |v| { fall: v } }
  row(kind, "読み取りの間隔（マイクロ秒）", intervals) { |v| { interval: v } }
  row(kind, "読み取りの停止（ミリ秒、平均0.1秒ごと）", stalls) { |v| { stall: v * 1000 } }
  row(kind, "通信中に点く照明（LEDの明るさは1000）", [300, 600, 1000, 2000]) { |v| { lamp: v, lamp_at: 700_000 } }
  row(kind, "通信の0.1秒前に点く照明（LEDの明るさは1000）", [300, 600, 1000, 2000]) { |v| { lamp: v, lamp_at: 100_000 } }
  row(kind, "送信側の時計の進み（ppm）", [100, 20_000, 50_000, 100_000]) { |v| { ppm: v } }
  row(kind, "ちらつき200、遅れ0.2と0.5ミリ秒、停止2ミリ秒に重ねた雑音", [30, 60, 100, 150]) do |v|
    { flicker: 200, rise: 200, fall: 500, ppm: 100, stall: 2000, noise: v }
  end
end
light.(:light, [1000, 4000, 6000, 8000], [2, 4, 6, 10], [500, 2000, 5000, 10_000])
light.(:morse, [1000, 10_000, 20_000, 40_000], [10, 20, 30, 40], [5000, 10_000, 20_000, 40_000])

part = ARGV[0].to_i
parts = ARGV[1].to_i
ROWS.each_with_index do |(kind, name, levels, way), i|
  next if i % parts != part

  results = levels.map do |level|
    settings = way.call(level)
    arrived = case kind
              when :sound then data(SoundLink.new(Noroshi[:itodenwa], **settings))
              when :radio then data(RadioLink.new(Noroshi[:packet1200], **settings))
              when :light then data(DataLight.new(baud: 100, **settings))
              else morse(MorseLight.new(wpm: 20, **settings))
              end
    "#{level}: #{arrived}"
  end
  puts "#{kind} | #{i} | #{name} | #{results.join('、')} |"
end
