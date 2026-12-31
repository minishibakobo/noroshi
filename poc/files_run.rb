# The proof of concept for files: two PicoRuby processes on this computer send one to each other, over
# TCP and over a pair of pseudo terminals that socat makes in the place of a UART. $RUBY is the
# PicoRuby. Exits with 1 if a file does not arrive as expected.
#
# $FORM (zmodem or ish), $LINE (tcp or tty) and $SETTINGS ("flip=5 lose=2") choose one way instead.
require "digest"
require "fileutils"
require "socket"
require "tmpdir"

PROGRAM = File.expand_path("files.rb", __dir__)
RUBY = ENV.fetch("RUBY")
DATA = Random.new(1).bytes(40_000)

# Yields what the receiver and the sender call a line of the +kind+.
def with_line(kind, dir)
  if kind == "tcp"
    # a port that is free now
    port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
    yield "listen:#{port}", "tcp:#{port}"
  else
    ends = %w[a b].map { |name| "#{dir}/tty.#{name}" }
    socat = spawn("socat", *ends.map { |path| "pty,raw,echo=0,link=#{path}" }, err: File::NULL)
    100.times { ends.all? { |path| File.exist?(path) } ? break : sleep(0.02) }
    begin
      yield(*ends.map { |path| "tty:#{path}" })
    ensure
      Process.kill("TERM", socat)
      Process.wait(socat)
    end
  end
end

# Sends the file once and returns whether both processes say that it went well.
def carry(form, line, dir, settings)
  with_line(line, dir) do |here, there|
    receiver = spawn(RUBY, PROGRAM, "receive", form, here, "#{dir}/in", *settings)
    sender = spawn(RUBY, PROGRAM, "send", form, there, "#{dir}/data.bin")
    ends = [receiver, sender].map { |pid| Process.detach(pid) }
    # an end that waits for one that has gone is stopped
    until ends.all? { |thread| thread.join(60) }
      ends.select(&:alive?).each { |thread| Process.kill("TERM", thread.pid) }
    end
    ends.all? { |thread| thread.value.success? }
  end
end

# With +there+, the files by name that are in the directory before, the file has to arrive under +as+ and
# leave them as they are.
wrong = 0
way = lambda do |title, form, line, settings, again: nil, there: {}, as: "data.bin", expected: true|
  Dir.mktmpdir do |dir|
    FileUtils.mkdir_p("#{dir}/in")
    there.each { |name, bytes| File.binwrite("#{dir}/in/#{name}", bytes) }
    File.binwrite("#{dir}/data.bin", DATA)
    puts "== #{title}#{"  [#{settings.join(' ')}]" unless settings.empty?}"
    $stdout.flush
    fine = carry(form, line, dir, settings)
    if again
      # what has come waits under a name of its own
      begun = Dir.children("#{dir}/in") - there.keys
      fine = carry(form, line, dir, again) && begun.size == 1 && begun != [as]
    end
    path = "#{dir}/in/#{as}"
    got = File.exist?(path) ? File.binread(path) : ""
    after = Dir.children("#{dir}/in").sort.to_h { |name| [name, File.binread("#{dir}/in/#{name}")] }
    same = fine && got == DATA && after == there.merge(as => DATA).sort.to_h
    puts "   結果: #{same ? "#{got.bytesize}バイトが一致（SHA-256 #{Digest::SHA256.hexdigest(got)[0, 12]}…）" : '届かなかった'}" \
         "#{'（予想どおり）' if !same && !expected}#{'  ← 予想と違う' if same != expected}", ""
    wrong += 1 if same != expected
  end
end

if ENV["FORM"] || ENV["LINE"] || ENV["SETTINGS"]
  form = ENV["FORM"] || "zmodem"
  line = ENV["LINE"] || "tcp"
  way.("#{form}、#{line}", form, line, (ENV["SETTINGS"] || "").split)
else
  way.("ZMODEM、TCP", "zmodem", "tcp", [])
  way.("ZMODEM、TCP、途中で切れて続きから", "zmodem", "tcp", %w[stop=15000], again: [])
  way.("ZMODEM、TCP、化けるバイトと欠けるバイト", "zmodem", "tcp", %w[flip=2 lose=2])
  way.("ZMODEM、擬似端末", "zmodem", "tty", [])
  way.("ZMODEM、擬似端末、化けるバイトと欠けるバイト", "zmodem", "tty", %w[flip=2 lose=2])
  way.("ish、TCP", "ish", "tcp", [])
  way.("ish、TCP、62行ごとに2行が消え、改行が変わる", "ish", "tcp", %w[drop=2 crlf=1])
  way.("ish、擬似端末、62行ごとに2行が消える", "ish", "tty", %w[drop=2])
  other = "関係のないファイル".b * 100
  { "ZMODEM" => "zmodem", "ish" => "ish" }.each do |name, form|
    way.("#{name}、同じ名前の別のファイルがある", form, "tcp", [], there: { "data.bin" => other }, as: "data-2.bin")
    way.("#{name}、同じファイルを受信済み", form, "tcp", [], there: { "data.bin" => DATA, "data-2.bin" => other }, as: "data-3.bin")
  end
  way.("ZMODEM、同じ名前の別のファイルがあり、途中で切れて続きから", "zmodem", "tcp", %w[stop=15000], again: [], there: { "data.bin" => other }, as: "data-2.bin")
  way.("ish、TCP、62行ごとに3行が消える", "ish", "tcp", %w[drop=3], expected: false)
end
puts wrong.zero? ? "すべて予想どおり" : "#{wrong}件が予想と違う"
exit wrong.zero?
