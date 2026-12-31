# The proof of concept for the board: three stations, of which a and c never meet. $RUBY is the
# PicoRuby. Exits with 1 if a post does not arrive everywhere, or if one is sent for nothing.
require "open3"
require "socket"
require "tmpdir"

PROGRAM = File.expand_path("board.rb", __dir__)
RUBY = ENV.fetch("RUBY")
$wrong = 0

def check(title, fine)
  puts "   結果: #{title}#{fine ? '' : '  ← 予想と違う'}", ""
  $wrong += 1 unless fine
end

Dir.mktmpdir do |dir|
  names = %w[a b c]
  names.each { |name| Dir.mkdir("#{dir}/#{name}") }
  run = lambda do |name, *command|
    out, status = Open3.capture2e(RUBY, PROGRAM, "#{dir}/#{name}", name, *command)
    abort "#{name} #{command.join(' ')}: #{out}" unless status.success?
    out.force_encoding("UTF-8")
  end
  meet = lambda do |one, other, *errors|
    port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
    puts "== #{one}と#{other}がつながる（TCP、このパソコンの中だけ）#{"  [#{errors.join(' ')}]" unless errors.empty?}"
    outputs = [[one, "listen:#{port}"], [other, "tcp:#{port}"]].map { |name, where| Thread.new { run.(name, "sync", where, *errors) } }.map(&:value)
    [one, other].zip(outputs) { |name, out| puts out.lines.map { |line| "   #{name}: #{line}" } }
    outputs
  end

  puts "== 投稿"
  posts = { "a" => ["のろしを上げました", "a" * 200], "b" => ["きょうは晴れ"], "c" => ["だれかいますか\n返事ください"] }
  posts.each { |name, texts| texts.each { |text| puts "   #{run.(name, 'post', text)}" } }
  7.times { |i| run.("a", "post", "知らせ #{i + 1}") }

  meet.("a", "b")
  check("aとbの一覧が同じ", run.("a", "list") == run.("b", "list"))
  meet.("b", "c", "flip=30", "lose=10")
  check("aと会っていないcに、aの投稿が届いた", run.("c", "read", "a-1") == "のろしを上げました\n" && run.("c", "read", "a-2") == "#{'a' * 200}\n")
  outputs = meet.("a", "b")
  check("aに渡ったのはcの投稿だけ", outputs[1].include?("given 1: c-1") && outputs[0].include?("given 0"))
  outputs = meet.("c", "b")
  check("同じものを持つ2局の間では、何も渡さない", outputs.all? { |out| out.include?("given 0") && out.include?("taken 0") })
  puts "== cの一覧", run.("c", "list").lines.map { |line| "   #{line.chomp[0, 60]}" }
  lists = names.map { |name| run.(name, "list") }
  check("3局とも#{lists[0].lines.size}件で同じ", lists.uniq.size == 1 && lists[0].lines.size == 11)
end
puts $wrong.zero? ? "すべて予想どおり" : "#{$wrong}件が予想と違う"
exit $wrong.zero?
