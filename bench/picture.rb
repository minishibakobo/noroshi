# Times a picture of a camera with a QR code on the PicoRuby that runs this: picture.rb NAME. bench of
# the Rakefile runs it on each build.
name = ARGV[0]
[[320, 5], [480, 5], [720, 10]].each do |side, version|
  encoder = QR::Encoder.new(version: version)
  text = "a" * encoder.capacity
  white = encoder.encode(text).bytes.map { |black| black == 1 ? "\0" : "\xFF" }.join
  seen = PictureSim::Camera.new(width: side, height: side, size: 75, turn: 5, noise: 5).take(white, width: encoder.side)
  finder = QRImage::Finder.new(width: side, height: side)
  decoder = QR::Decoder.new(margin: 0)
  dots = nil
  start = Machine.uptime_us
  10.times { dots = finder.find(seen)[0] }
  middle = Machine.uptime_us
  got = nil
  10.times { got = decoder.decode(dots) }
  last = Machine.uptime_us
  raise "read #{got.inspect}" if got != text

  puts "#{name}: #{side}x#{side}, version #{version}: find #{(middle - start) / 10_000.0} ms, decode #{(last - middle) / 10_000.0} ms"
end
