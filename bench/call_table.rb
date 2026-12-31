# Makes tables of Markdown of what bench/call.js has measured: call_table.rb FILE
require "json"

runs = File.readlines(ARGV[0]).map { |line| JSON.parse(line) }
WAYS = { "direct" => "直結", "tab" => "タブの共有", "device" => "拡張のマイクとカメラ", "microphone" => "ブラウザのマイク" }.freeze

median = ->(all) { all.compact.sort.then { |some| some[some.size / 2] } }
number = ->(value) { value.round(value < 100 ? 1 : 0).to_s.gsub(/(\d)(?=(\d{3})+$)/, '\1,') }
# The middle of the runs, and the least and the most of them.
range = lambda do |some, scale = 1, &value|
  all = some.map { |run| (value.call(run) || 0) * scale }
  least, most = all.minmax.map(&number)
  least == most ? least : "#{number.(median.(all))}（#{least}〜#{most}）"
end

call = lambda do |run|
  audio, video, scale, codec, stereo = run["call"].values_at("audio", "video", "scale", "codec", "stereo")
  run["kind"] == "sound" ? "#{audio}kbps#{stereo ? '、ステレオ' : ''}" : "#{codec}、#{720 / scale}p、#{video}kbps"
end
what = lambda do |run|
  run["kind"] == "sound" ? "#{run['baud']}bps、1通#{run['size']}バイト" : "版#{run['version']}を#{run['tiles']}つ、毎秒#{run['rate']}枚"
end

runs.group_by { |run| run["name"] }.each do |name, some|
  puts "\n#{name}\n\n"
  sound = some[0]["kind"] == "sound"
  puts "| 通り道 | 送り方 | 通話の設定 | 中身のバイト/秒 | 届いた% | 片道ミリ秒 | #{sound ? '声用の処理' : '見た絵/秒 | 1枚の計算ミリ秒 | 通話のコマ/秒'} | 回数 |"
  puts "|#{' --- |' * (sound ? 8 : 10)}"
  some.group_by { |run| run.values_at("way", "baud", "size", "version", "tiles", "rate", "processed", "call") }.each_value do |same|
    first = same[0]
    delay = median.(same.map { |run| run["result"]["delay"] })
    row = [WAYS[first["way"]], what.(first), first["way"] == "direct" ? "なし" : call.(first), range.(same) { |run| run["result"]["bytes"] },
           range.(same, 100) { |run| [run["result"]["share"], 1].min }, delay || "-"]
    if sound
      row << (first["processed"] ? "入" : "切")
    else
      row << range.(same) { |run| run["result"]["pictures"] } << range.(same) { |run| run["result"]["spent"] } << range.(same) { |run| run["told"]["shown"] }
    end
    puts "| #{(row << same.size).join(' | ')} |"
  end
end
