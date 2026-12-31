# Finds and decodes codes in many pictures, some of them nothing but noise, and tells how much memory
# the process has after each part: load.rb PICTURES. A part must not need more than the one before.
count = ARGV[0].to_i

def memory = File.open("/proc/self/status", "r") { |file| file.read }.split("VmRSS:")[1].to_i

random = PictureSim::Random.new(7)
encoder = QR::Encoder.new(version: 4)
decoder = QR::Decoder.new(margin: 0)
pictures = Array.new(8) do |i|
  white = encoder.encode("load #{i}").bytes.map { |black| black == 1 ? "\0" : "\xFF" }.join
  PictureSim::Camera.new(width: 160, height: 160, turn: i * 40, size: 65, noise: i, seed: i + 1).take(white, width: encoder.side)
end
4.times do |i|
  noise = "\0" * 25_600
  noise.bytesize.times { |at| noise.setbyte(at, random.next16 >> 8) }
  pictures << noise << "\0" * (6400 * i) + "\xFF" * (25_600 - 6400 * i)
end
finder = QRImage::Finder.new(width: 160, height: 160)
sizes = Array.new(5) do
  read = 0
  (count / 5).times do |n|
    found = finder.find(pictures[n % 16])
    read += 1 if found.any? { |dots| decoder.decode(dots) == "load #{n % 16}" }
    # a finder that is thrown away gives its memory back
    QRImage::Finder.new(width: 160, height: 160) if n % 10 == 0
  end
  raise "only #{read} of #{count / 10} were read" if read < count / 10 - 8

  GC.start
  memory
end
puts "#{count} pictures, memory after each fifth: #{sizes.map { |size| "#{size} KB" }.join(', ')}"
raise "the memory grows" if sizes[4] > sizes[1] + 2000
