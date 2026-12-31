# Puts a page of the directory ARGV[0] in one file, ARGV[1], which loads nothing: a page that was opened
# from the disk, or one with a policy, may not. It is noroshi.html or noroshi_speed.html.
require "json"

dir, out = ARGV
speed = out == "noroshi_speed.html"
html = speed ? "speed.html" : "index.html"
# in the order in which one needs the other
programs = speed ? %w[page.rb speed.rb] : %w[page.rb sound.rb codes.rb main.rb]
scripts = %w[dom.js place.js audio.js camera.js ruby.js] + (speed ? %w[speed.js] : %w[sound.js codes.js main.js])
read = ->(name) { File.binread("#{dir}/#{name}").force_encoding("UTF-8") }
# the scripts one after the other, without what joins them as modules
parts = scripts.map { |name| read.(name).gsub(/^import .*\n/, "").gsub(/^export (?=class|const|async function|function)/, "") }
picoruby = read.("picoruby.js").sub("export default Module;", "return Module;")
script = <<~JS
  #{parts.join("\n")}
  const create = (() => { #{picoruby} })();
  const wasm = Uint8Array.from(atob("#{[File.binread("#{dir}/picoruby.wasm")].pack('m0')}"), (c) => c.charCodeAt(0));
  start({ create, wasm, ruby: #{programs.map { |name| read.(name) }.join("\n").to_json.gsub("</", "<\\/")} }).catch((error) => { document.getElementById("state").textContent = String(error); });
JS
abort "a script holds the end of a script or is still a module" if script.include?("</script") || script.match?(/^(import|export) /)
page = read.(html)
one = page.sub(%r{(<script type="module" id="start">\n).*?(</script>)}m) { "#{$1}#{script}#{$2}" }
abort "#{html} has no script to replace" if one == page
# quirc is in PicoRuby here and wants its licence to be where it is
licence = File.read("#{__dir__}/../picoruby-qr_image/lib/quirc/LICENSE")
one = one.sub("<head>\n") { "#{$&}<!--\n#{licence}-->\n" }
File.write("#{dir}/#{out}", one)
puts "#{dir}/#{out}: #{one.bytesize / 1024} KB"
