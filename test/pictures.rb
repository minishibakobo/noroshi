# Counts the QR codes that are read from pictures of a camera that get worse and worse, for a part of
# the rows: pictures.rb PART PARTS. The Rakefile puts the rows together.
part, parts = ARGV.map { |argument| argument.to_i }
COUNT = 20
VERSIONS = [3, 6, 10].freeze
WAYS = [
  ["そのまま", {}, [{}]],
  ["1点あたりの画素", {}, [40, 30, 25, 20, 15].map { |tenths| { dot: tenths } }],
  ["回転（度）", { size: 65 }, [15, 45, 90, 200].map { |turn| { turn: turn } }],
  ["奥への傾き（%）", { size: 65 }, [10, 20, 30, 40, 50].map { |tilt| { tilt: tilt } }],
  ["ぼけ（画素）", {}, [1, 2, 3, 4, 5].map { |blur| { blur: blur } }],
  ["雑音（実効値）", {}, [10, 20, 30, 40].map { |noise| { noise: noise } }],
  ["片側の暗さ（%）", {}, [20, 40, 50, 60, 70].map { |shade| { shade: shade } }],
  ["黒と白の差", {}, [80, 40, 20, 10].map { |swing| { black: 100, white: 100 + swing, around: 100 + swing / 2 } }],
  ["手持ちのつもり、720画素", { side: 720, size: 65, turn: 8, tilt: 15, shade: 20, blur: 1 }, [10, 20, 30].map { |noise| { noise: noise } }],
  ["手持ちのつもり", { size: 65, turn: 8, tilt: 15, shade: 20, blur: 1 }, [10, 20, 30].map { |noise| { noise: noise } }]
].freeze

decoder = QR::Decoder.new(margin: 0)
WAYS.each_with_index do |(name, settings, steps), i|
  next if i % parts != part

  settings = settings.dup
  side = settings.delete(:side) || 480
  finder = QRImage::Finder.new(width: side, height: side)
  cells = VERSIONS.map do |version|
    encoder = QR::Encoder.new(version: version)
    counts = steps.map do |step|
      way = settings.merge(step)
      dot = way.delete(:dot)
      way[:size] = encoder.side * dot * 10 / 480 if dot # in percent, from tenths of a place
      read = 0
      COUNT.times do |n|
        text = "#{i} #{n} " + "a" * (encoder.capacity - 8)
        white = encoder.encode(text).bytes.map { |black| black == 1 ? "\0" : "\xFF" }.join
        # a little to the side and turned each time, so that the dots do not lie on the places in the same way
        seen = PictureSim::Camera.new(width: side, height: side, x: n % 5 - 2, y: n / 5 - 2, seed: n + 1,
                                      **way.merge(turn: (way[:turn] || 0) + n % 7 - 3)).take(white, width: encoder.side)
        read += 1 if finder.find(seen).any? { |dots| decoder.decode(dots) == text }
      end
      value = dot ? "#{dot / 10}.#{dot % 10}" : (step[:white] ? step[:white] - 100 : step.values.first)
      value ? "#{value}: #{read}" : read.to_s
    end
    counts.join("、")
  end
  puts "picture | #{i} | #{name} | #{cells.join(' | ')} |"
end
