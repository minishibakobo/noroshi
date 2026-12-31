# Compares the gems on the PicoRuby in $RUBY with other programs: WAV files with Python's wave, and
# FSK with minimodem, packet radio with Dire Wolf, ZMODEM with lrzsz, ish with goish,
# QR codes with qrencode and the coding of a fax with libtiff. Nothing of them goes into a gem. $GOISH is the command of goish; without it that part is passed over.
require "digest"
require "open3"
require "tmpdir"

def run(*command, **options)
  out, err, status = Open3.capture3(*command, **options)
  abort "#{command.join(' ')}: #{err}#{out}" unless status.success?
  out.b
end

def picoruby(source) = Dir.mktmpdir { |dir| File.write("#{dir}/a.rb", source) && run(ENV.fetch("RUBY"), "#{dir}/a.rb") }

def python(source, *arguments) = run("python3", "-I", "-c", source, *arguments)

# The bytes of the picture in the TIFF file +data+.
def strips(data)
  at = data[4, 4].unpack1("V")
  tags = Array.new(data[at, 2].unpack1("v")) do |i|
    tag, type, count, value = data[at + 2 + i * 12, 12].unpack("vvVV")
    size = type == 3 ? 2 : 4
    list = count * size <= 4 ? [value].pack("V") : data[value, count * size]
    [tag, list.unpack(type == 3 ? "v*" : "V*").first(count)]
  end.to_h
  tags[273].zip(tags[279]).map { |from, size| data[from, size] }.join
end

def check(name, expected, actual)
  puts "#{expected == actual ? 'ok' : 'FAILED'}  #{name}"
  return if expected == actual

  puts "  expected #{expected.inspect[0, 300]}\n  got      #{actual.inspect[0, 300]}"
  $failed = true
end

READ = <<~RUBY
  def receive(path, baud)
    File.open(path, "rb") do |file|
      wav = WAV::Reader.new(file)
      demodulator = FSK::Demodulator.new(sample_rate: wav.sample_rate, baud: baud)
      bits = ""
      while pcm = wav.read(512)
        bits << demodulator.demodulate(pcm)
      end
      bits << demodulator.demodulate("\\0" * 2000)
    end
  end
RUBY

random = Random.new(1)
MINIMODEM = %w[-M 1200 -S 2200].freeze

Dir.mktmpdir do |dir|
  ours = "#{dir}/ours.wav"
  theirs = "#{dir}/theirs.wav"

  # WAV
  pcm = random.bytes(20_000)
  File.binwrite("#{dir}/pcm", pcm)
  picoruby <<~RUBY
    File.open(#{ours.dump}, "wb") do |file|
      wav = WAV::Writer.new(file, sample_rate: 44100)
      pcm = File.open("#{dir}/pcm", "rb") { |f| f.read }
      wav.write(pcm.byteslice(0, 7000))
      wav.write(pcm.byteslice(7000, 13000))
      wav.close
    end
  RUBY
  got = python("import sys, wave, hashlib\nw = wave.open(sys.argv[1])\n" \
               "print(w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes(), hashlib.sha256(w.readframes(99999)).hexdigest())", ours)
  check("Python reads what WAV::Writer wrote", "1 2 44100 10000 #{Digest::SHA256.hexdigest(pcm)}\n", got)

  python("import sys, wave\nw = wave.open(sys.argv[2], 'wb')\nw.setnchannels(int(sys.argv[3])); w.setsampwidth(2); w.setframerate(11025)\n" \
         "w.writeframes(open(sys.argv[1], 'rb').read()); w.close()", "#{dir}/pcm", theirs, "1")
  got = picoruby("wav = WAV::Reader.new(File.open(#{theirs.dump}, 'rb')); print wav.sample_rate, ' '\n" \
                 "while pcm = wav.read(333); print pcm; end")
  check("WAV::Reader reads what Python wrote", "11025 ".b + pcm, got)

  # FSK: bits with no frame around them
  bits = Array.new(560) { random.rand(2) }.join
  picoruby <<~RUBY
    bits = ""
    ("01111110" * 4 + "#{bits}" + "10101010").each_char { |c| bits << (c == "1" ? "\\1" : "\\0") }
    File.open(#{ours.dump}, "wb") do |file|
      wav = WAV::Writer.new(file, sample_rate: 8000)
      wav.write("\\0" * 8000 + FSK::Modulator.new(sample_rate: 8000, baud: 100).modulate(bits) + "\\0" * 8000)
      wav.close
    end
  RUBY
  got = run("minimodem", "--rx", "100", *MINIMODEM, "--startbits", "0", "--stopbits", "0", "--sync-byte", "0x7e",
            "--binary-raw", "8", "-q", "-f", ours).delete("^01")
  mine = picoruby("#{READ}receive(#{ours.dump}, 100).each_byte { |b| print b }")
  check("minimodem reads the bits FSK::Modulator sent", true, got.include?(bits))
  check("FSK::Demodulator reads the same bits", true, mine.include?(bits))

  # FSK: what minimodem sends, a start bit, 8 bits and a stop bit for each byte
  text = "The quick brown fox jumps over the lazy dog. 0123456789"
  frames = text.bytes.map { |byte| "0#{format('%08b', byte).reverse}1" }.join
  [[100, 8000], [300, 8000], [1200, 48000]].each do |baud, rate|
    run("minimodem", "--tx", baud.to_s, "-8", *MINIMODEM, "-R", rate.to_s, "-f", theirs, stdin_data: text)
    got = picoruby("#{READ}receive(#{theirs.dump}, #{baud}).each_byte { |b| print b }")
    check("FSK::Demodulator reads what minimodem sent at #{baud} bps", true, got.include?(frames))
  end

  # Packets, with the parts joined as links.rb joins them
  join = %w[lib/noroshi.rb protocols/packet1200.rb test/links.rb].map { |file| File.read("#{__dir__}/../#{file}") }.join("\n")
  # what atest prints of each packet: N0CALL-1>NOROSI,WIDE1-1:hello
  atest = ->(path) { run("atest", path).gsub(/\e\[[0-9;]*[A-Za-z]/n, "").scan(/^\[0\] (.*?)(?:<0x0a>)?$/n).flatten }
  receive = <<~RUBY
    def packets(path)
      File.open(path, "rb") do |file|
        wav = WAV::Reader.new(file)
        demodulator = FSK::Demodulator.new(sample_rate: wav.sample_rate, baud: 1200)
        line = NRZI::Decoder.new
        frames = HDLC::Decoder.new(max_size: 328)
        while pcm = wav.read(4096)
          frames.decode(line.decode(demodulator.demodulate(pcm))).each do |bytes|
            frame = AX25::Decoder.new.decode(bytes)
            puts "\#{frame.source}>\#{[frame.destination, *frame.path].join(',')}:\#{frame.info.chomp}" if frame
          end
        end
      end
    end
  RUBY
  noroshi = ->(path) { picoruby("#{receive}packets(#{path.dump})").lines(chomp: true) }

  characters = [*"A".."Z", *"a".."z", *"0".."9", " ", ".", ","]
  texts = [1, 2, 17, 64, 128, 255, 256].map { |size| Array.new(size) { characters.sample(random: random) }.join.sub(/\A /, "x").sub(/ \z/, "x") }
  paths = [[], ["WIDE1-1"], %w[R1 R2-2 R3-15], %w[A B C D E F G H-8]]
  sent = texts.flat_map { |text| paths.map { |path| ["N0CALL-#{1 + random.rand(15)}", path, text] } }
  picoruby <<~RUBY
    #{join}
    File.open(#{ours.dump}, "wb") do |file|
      wav = WAV::Writer.new(file, sample_rate: 24_000)
      modulator = FSK::Modulator.new(sample_rate: 24_000, baud: 1200)
      line = NRZI::Encoder.new
      #{sent.inspect}.each do |source, path, text|
        frame = AX25::Encoder.new(source: source, destination: "NOROSI", path: path).encode(text)
        wav.write(modulator.modulate(line.encode(HDLC::Encoder.new(head: 45, tail: 3).encode(frame))) + "\\0" * 4800)
      end
      wav.close
    end
  RUBY
  lines = sent.map { |source, path, text| "#{source}>#{['NOROSI', *path].join(',')}:#{text}" }
  check("Dire Wolf reads the #{lines.size} packets noroshi sent", lines, atest.(ours))
  check("noroshi reads them too", lines, noroshi.(ours))

  # Dire Wolf sends the line feed too, so there is room for 255 bytes
  lines = lines.first(24)
  run("gen_packets", "-o", theirs, "-", stdin_data: lines.map { |line| "#{line}\n" }.join)
  check("noroshi reads the #{lines.size} packets Dire Wolf sent", atest.(theirs), noroshi.(theirs))
  check("they are the ones it was given", lines, noroshi.(theirs))

  puts "packets that arrive in noise     Dire Wolf  noroshi"
  noisy = [["Dire Wolf's 100, ever noisier", "#{dir}/noisy.wav"]]
  run("gen_packets", "-n", "100", "-o", noisy[0][1])
  noisy += [12, 10, 9, 8, 7].map { |cn| ["noroshi's 50, FM of #{cn} dB C/N", "#{dir}/#{cn}.wav", cn] }
  noisy.map do |_, path, cn|
    Thread.new do
      picoruby(<<~RUBY) if cn
        #{join}
        File.open(#{path.dump}, "wb") do |file|
          wav = WAV::Writer.new(file, sample_rate: 24_000)
          way = FMSim::Path.new(sample_rate: 24_000, cn: #{cn}, seed: 5)
          sender = ProtocolSender.new(Noroshi[:packet1200], source: "N0CALL-1", head: 20)
          50.times { |i| wav.write(way.pass(sender.sound(sender.bits("packet \#{i} " + "abcdefgh" * 4)))) }
          wav.close
        end
      RUBY
      [atest, noroshi].map { |reader| reader.(path).size }
    end
  end.map(&:value).zip(noisy) do |counts, (name)|
    puts format("  %-30s %9d  %7d", name, *counts)
    # as good as the other but for a tenth, and for 3 where there are few
    check("noroshi keeps up", true, counts[1] >= counts[0] * 9 / 10 - 3)
  end

  # ZMODEM, over TCP on this computer
  files = "#{__dir__}/../poc/files.rb"
  port = 40_000 + Process.pid % 20_000
  zmodem = lambda do |title, theirs_command, direction, path, settings = [], expected: pcm|
    port += 1
    into = Dir.mktmpdir(nil, dir)
    other = spawn("socat", "TCP-LISTEN:#{port},bind=127.0.0.1,reuseaddr", "SYSTEM:cd #{into} && #{theirs_command}", err: File::NULL)
    fine = system(ENV.fetch("RUBY"), files, direction, "zmodem", "tcp:#{port}", path || into, *settings, out: File::NULL)
    Process.wait(other)
    check(title, true, fine && Dir["#{into}/*"].map { |file| File.binread(file) } == [expected].flatten(1))
  end
  zmodem.("noroshi receives from sz", "sz -b #{dir}/pcm", "receive", nil)
  zmodem.("noroshi receives from sz with all controls escaped", "sz -b -e #{dir}/pcm", "receive", nil)
  zmodem.("noroshi receives from sz with check values of 16 bits", "sz -b -o #{dir}/pcm", "receive", nil)
  zmodem.("noroshi receives from sz with pieces of 8 KB", "sz -b -8 #{dir}/pcm", "receive", nil)
  zmodem.("noroshi receives from sz with a window", "sz -b -w 2048 #{dir}/pcm", "receive", nil)
  zmodem.("noroshi receives from sz over a bad line", "sz -b #{dir}/pcm", "receive", nil, %w[flip=2 lose=2])
  zmodem.("rz receives from noroshi", "rz -b -q", "send", "#{dir}/pcm")
  zmodem.("rz with all controls escaped", "rz -b -q -e", "send", "#{dir}/pcm")
  zmodem.("rz with a buffer of 1 KB", "rz -b -q -B 1024", "send", "#{dir}/pcm")
  # the first half is there
  zmodem.("rz goes on from the middle", "head -c 9000 #{dir}/pcm > pcm && rz -b -q -r", "send", "#{dir}/pcm")

  # QR codes: the same squares as qrencode, in all versions and levels
  if system("which", "qrencode", out: File::NULL)
    list = (1..10).to_a.product([0, 1, 2, 3], [1, 7, nil])
    ours = picoruby(<<~RUBY).lines.map(&:chomp)
      #{list.inspect}.each do |version, level, size|
        size ||= QRKernel.capacity(version, level)
        bytes = Array.new(size) { |i| (97 + (i * i + version) % 26).chr }.join
        puts bytes
        8.times { |mask| puts QRKernel.encode(bytes, version, level, mask).bytes.map { |dot| dot.to_s }.join }
      end
    RUBY
    same = list.each_with_index.count do |(version, level, _), i|
      text, *squares = ours[i * 9, 9]
      their = run("qrencode", "-8", "-v", version.to_s, "-l", %w[L M Q H][level], "-m", "0", "-t", "ASCII", "-o", "-", text)
      squares.include?(their.lines.map { |line| line.chomp.scan(/../).map { |dot| dot == "##" ? "1" : "0" }.join }.join)
    end
    check("the #{list.size} QR codes that qrencode writes", list.size, same)
  else
    puts "passed over: QR codes with qrencode"
  end

  # the coding of a fax: libtiff reads the rows and writes them again
  if system("which", "fax2tiff", out: File::NULL)
    [1, 8, 37, 64, 1728, 2560].each do |width|
      # every run length once in white and once in black, and short runs
      picture = "RUNS = ((1..64).to_a + (2..39).map { |n| n * 64 }).select { |run| run <= #{width} }\n" \
                "ROWS = RUNS.map { |run| [\"\\0\" * run + \"\\1\" * (#{width} - run), \"\\1\" * run + \"\\0\" * (#{width} - run)] }.flatten\n" \
                "ROWS << Array.new(#{width}) { |i| i % 3 == 0 ? \"\\1\" : \"\\0\" }.join\n"
      bits = picoruby("#{picture}encoder = T4::Encoder.new(width: #{width})\nROWS.each { |row| print encoder.encode(row).bytes.map { |bit| bit.to_s }.join }\n" \
                      "print encoder.finish.bytes.map { |bit| bit.to_s }.join")
      File.binwrite("#{dir}/a.g3", [bits].pack("B*"))
      run("fax2tiff", "-M", "-7", "-5", "-p", "-m", "-c", "-X", width.to_s, "-o", "#{dir}/a.tif", "#{dir}/a.g3")
      File.binwrite("#{dir}/their.bits", strips(File.binread("#{dir}/a.tif")).unpack1("B*"))
      got = picoruby("#{picture}text = File.open('#{dir}/their.bits', 'rb') { |f| f.read }\nbits = text.bytes.map { |byte| byte == 49 ? \"\\1\" : \"\\0\" }.join\n" \
                     "decoder = T4::Decoder.new(width: #{width})\nrows = decoder.decode(bits + T4::Encoder.new(width: #{width}).finish)\n" \
                     "print rows[0, ROWS.size] == ROWS, ' ', decoder.damaged")
      check("rows of #{width} dots through fax2tiff", "true 0", got)
    end
  else
    puts "passed over: rows of a fax with libtiff"
  end

  # ish
  goish = ENV["GOISH"]
  puts "passed over: ish with goish, as GOISH names no command" unless goish
  if goish
    { jis7: ["-7", 60], jis8: ["-8", 66], sjis: ["-s", 70] }.each do |form, (flag, bytes)|
      encode = ->(size) { picoruby("data = File.open('#{dir}/pcm', 'rb') { |f| f.read(#{size}) || '' }\nprint Ish::Encoder.new(name: 'pcm', form: :#{form}).encode(data)") }
      decode = lambda do |path|
        picoruby("decoder = Ish::Decoder.new\ndata = decoder.decode(File.open(#{path.dump}, 'rb') { |f| f.read })\n" \
                 "data << decoder.finish\nprint decoder.complete? ? 'whole ' : 'broken ', data")
      end
      whole = ->(text) { File.binwrite("#{dir}/x.ish", text); run(goish, "-o", "-", "#{dir}/x.ish") }
      [0, 1, bytes - 2, bytes - 1, bytes * bytes - 2, bytes * bytes - 1, 20_000].each do |size|
        data = pcm.byteslice(0, size)
        File.binwrite("#{dir}/pcm.#{size}", data)
        run(goish, flag, "-n", "pcm", "-o", "#{dir}/their.ish", "-f", "#{dir}/pcm.#{size}")
        their = File.binread("#{dir}/their.ish")
        mine = encode.(size)
        plain = ->(text) { text.lines.reject { |line| line.start_with?("<<<", "---") }.drop(3) }
        check("#{form} of #{size} bytes has the lines goish writes", plain.(their), plain.(mine))
        check("goish reads it", data, whole.(mine))
        check("noroshi reads what goish wrote", "whole ".b + data, decode.("#{dir}/their.ish"))
      end
      # 2 lines of each block lost, and 3 of one
      mine = encode.(20_000).lines
      their = File.readlines("#{dir}/their.ish", mode: "rb")
      [["noroshi", mine], ["goish", their]].each do |who, lines|
        body = lines.each_index.reject { |i| i < 4 || lines[i].start_with?("---") }
        lost = body.each_slice(bytes + 2).flat_map { |block| block.sample(2, random: random) }
        text = lines.reject.with_index { |_, i| lost.include?(i) }.join
        File.binwrite("#{dir}/lost.ish", text)
        check("goish makes up for 2 lines lost of each block of #{who} in #{form}", pcm, whole.(text))
        check("noroshi does too", "whole ".b + pcm, decode.("#{dir}/lost.ish"))
        File.binwrite("#{dir}/lost.ish", lines.reject.with_index { |_, i| body[bytes + 10, 3].include?(i) }.join)
        check("noroshi says that 3 are too many", "broken ".b + pcm.byteslice(0, bytes * bytes), decode.("#{dir}/lost.ish"))
        _, _, status = Open3.capture3(goish, "-o", "-", "#{dir}/lost.ish")
        check("and goish does", false, status.success?)
      end
      # in pieces, as a file that is too large for the memory
      pieces = picoruby("encoder = Ish::Encoder.new(name: 'pcm', form: :#{form}, size: 20_000)\n" \
                        "File.open('#{dir}/pcm', 'rb') { |f| 20.times { print encoder.encode(f.read(1000)) } }")
      check("the same in pieces", mine.join, pieces)
    end
  end
end
exit 1 if $failed
