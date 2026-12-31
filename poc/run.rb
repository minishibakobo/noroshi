# The proof of concept: two PicoRuby processes talk through imitated air, and the text that arrives
# is compared with the text sent. $RUBY is the PicoRuby. Exits with 1 if a talk does not end as
# expected, and some are expected to fail: they show that the air is not a straight wire.
#
# $KIND (sound, protected, picture, light, morse or radio), $WAY ("noise=9000 echo=30"), $FLIP, $DROP, $EXTRA (errors in 10000
# bits), $SEED and $TEXT choose one talk instead.
# $CALL is the call sign of A on the imitated radio. No radio is keyed: the air is a file.
require "fileutils"

ROOT = File.expand_path("..", __dir__)
OUT = "#{ROOT}/build/poc"
SOUND = { noise: 6000, echo: 20, echo_us: 52_500, ppm: 100 }.freeze
RADIO = { cn: 14, offset: 500, cut_ms: 200, txdelay: 300 }.freeze
ROUGH = { noise: 15_000, gap_ms: 2000, gap_every_ms: 30_000 }.freeze
PICTURE = { noise: 3000, echo: 10, echo_us: 52_500, ppm: 100, gap_ms: 20, gap_every_ms: 5000, oneway: 1 }.freeze
LIGHT = { noise: 30, flicker: 200, rise: 200, fall: 500, ppm: 100, stall: 2000 }.freeze
TEXTS = { "sound" => "もしもし、糸電話です", "protected" => "雑音の中でも、途切れても、のろしは届きます。訂正が2段です。", "light" => "のろしが見えますか", "picture" => "NOROSHI https://example.com", "morse" => "CQ DE NOROSHI",
          "radio" => "のろしの試験です" }.freeze
KINDS = { "sound" => ["音（hdlc + fsk、100bps）", SOUND],
          "protected" => ["訂正つきの音（リードソロモン + hdlc + 畳み込み + fsk、100bps）", ROUGH], "picture" => ["QRコードの絵（qr + t4 + fsk、300bps）、zbarimgで読む", PICTURE],
          "light" => ["光（hdlc + ook、100bps）", LIGHT],
          "morse" => ["モールス（20wpm）", LIGHT], "radio" => ["仮想の無線（ax25 + hdlc + nrzi + fsk、1200bps、FM）", RADIO] }.freeze

# Lets A ask and B answer. Returns what each got.
def talk(kind, way, text)
  dir = "#{OUT}/#{kind}"
  FileUtils.rm_rf(dir)
  FileUtils.mkdir_p(dir)
  program = "#{dir}/program.rb"
  File.binwrite(program, File.binread("#{ROOT}/poc/app.rb") + File.binread("#{ROOT}/poc/station.rb"))
  seed = way.fetch(:seed, 1)
  pids = [["b", "a", { "CALL" => "N0CALL-2" }, seed],
          ["a", "b", { "TEXT" => text, "CALL" => ENV["CALL"] || "N0CALL-1" }, seed + 1]].map do |name, peer, env, own|
    settings = way.merge(seed: own).map { |key, value| "#{key}=#{value}" }
    spawn({ "TEXT" => nil }.merge(env), ENV.fetch("RUBY"), program, kind, name, peer, dir, *settings)
  end
  failed = pids.map { |pid| Process.wait2(pid)[1] }.reject(&:success?)
  abort "a process of #{kind} broke: #{failed.inspect}" unless failed.empty?
  # another program reads the code in the picture
  if kind == "picture" && File.exist?("#{dir}/b.pbm")
    got = IO.popen(["zbarimg", "-q", "--raw", "-Sdisable", "-Sqrcode.enable", "#{dir}/b.pbm"], err: File::NULL, &:read).chomp
    File.binwrite("#{dir}/b.got", got) unless got.empty?
  end
  [pids, *%w[b a].map { |name| File.read("#{dir}/#{name}.got", encoding: "UTF-8") if File.exist?("#{dir}/#{name}.got") }]
end

wrong = 0
show = lambda do |kind, way, text, expected|
  (pid_b, pid_a), at_b, at_a = talk(kind, way, text)
  oneway = way[:oneway] == 1
  arrived = at_b == text && (oneway || at_a == "OK #{text}")
  from = %w[b a].map { |name| path = "#{OUT}/#{kind}/#{name}.from"; "  [#{File.read(path)}]" if File.exist?(path) }
  puts "== #{KINDS[kind][0]}", "   悪条件      #{way.map { |key, value| "#{key}=#{value}" }.join(' ')}",
       "   Aが送った   #{text}  (プロセス #{pid_a})", "   Bが受けた   #{at_b || '（何も届かない）'}  (プロセス #{pid_b})#{from[0]}"
  puts "   Aが受けた   #{at_a || '（何も届かない）'}#{from[1]}" unless oneway
  verdict = (oneway ? "届いた" : "往復した") if arrived
  verdict ||= oneway ? "届かなかった" : "往復しなかった"
  puts "   結果        #{verdict}#{'（予想どおり）' if expected == arrived && !expected}#{'  ← 予想と違う' if expected != arrived}", ""
  wrong += 1 if expected != arrived
end

chosen = %w[KIND WAY FLIP DROP EXTRA SEED TEXT].select { |name| ENV[name] }
if chosen.empty?
  KINDS.each do |kind, (_, way)|
    if kind == "picture" && !system("which", "zbarimg", out: File::NULL)
      puts "== QRコードの絵は飛ばす: zbarimgがない", ""
      next
    end
    show.(kind, way.merge(oneway: 1), TEXTS[kind], true) if kind == "radio"
    show.(kind, way, TEXTS[kind], true)
  end
  puts "-- ここからは、届かないはずの条件", ""
  show.("sound", SOUND.merge(noise: 20_000), TEXTS["sound"], false)
  # what the codes made up for above
  show.("sound", ROUGH, TEXTS["protected"], false)
  show.("picture", PICTURE.merge(noise: 12_000), TEXTS["picture"], false) if system("which", "zbarimg", out: File::NULL)
  show.("light", LIGHT.merge(flicker: 2000), TEXTS["light"], false)
  show.("morse", LIGHT.merge(flicker: 2000), TEXTS["morse"], false)
  show.("light", LIGHT.merge(flip: 300), TEXTS["light"], false)
  show.("radio", RADIO.merge(oneway: 1, cn: 5), TEXTS["radio"], false)
  # shorter than the part at the start that is not heard
  show.("radio", RADIO.merge(oneway: 1, txdelay: 150), TEXTS["radio"], false)
else
  kinds = ENV["KIND"] ? [ENV["KIND"]] : KINDS.keys
  kinds.each do |kind|
    abort "KIND is one of #{KINDS.keys.join(', ')}" unless KINDS[kind]
    way = ENV["WAY"] ? ENV["WAY"].split.to_h { |pair| pair.split("=") }.to_h { |key, value| [key.to_sym, Integer(value)] } : KINDS[kind][1].dup
    %w[FLIP DROP EXTRA SEED].each { |name| way[name.downcase.to_sym] = Integer(ENV[name]) if ENV[name] }
    abort "Morse code has no bits: FLIP, DROP and EXTRA are for the others" if kind == "morse" && ENV["KIND"] && way.keys.intersect?(%i[flip drop extra])
    %i[flip drop extra].each { |key| way.delete(key) } if kind == "morse"
    show.(kind, way, ENV["TEXT"]&.dup&.force_encoding("UTF-8") || TEXTS[kind], true)
  end
end
puts wrong.zero? ? "すべて予想どおり" : "#{wrong}件が予想と違う"
exit wrong.zero?
