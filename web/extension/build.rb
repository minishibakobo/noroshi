# Puts the extension together in the directory ARGV[1], from the pages in the directory ARGV[0].
require "fileutils"

Encoding.default_external = "UTF-8"
from, to = ARGV
own = __dir__
FileUtils.rm_rf(to)
FileUtils.mkdir_p(to)
FileUtils.cp(Dir["#{from}/*.{js,rb,wasm}"].reject { |file| file.end_with?("one_file.rb") } + Dir["#{own}/*.{js,json}"], to)
# an extension runs no script that stands in a page or in a string
script = /<script type="module" id="start">\n(.*?)<\/script>/m
{ "index.html" => "start.js", "speed.html" => "start_speed.js" }.each do |name, file|
  page = File.read("#{from}/#{name}")
  start = page[script, 1] or abort "#{name} has no script"
  File.write("#{to}/#{file}", start)
  File.write("#{to}/#{name}", page.sub(script, "<script type=\"module\" src=\"#{file}\"></script>"))
end
FileUtils.chmod(0o644, "#{to}/picoruby.wasm")
worklet = File.read("#{from}/audio.js")[/const WORKLET = `(.*?)`;/m, 1] or abort "audio.js has no worklet"
File.write("#{to}/capture.js", worklet)
# quirc is in PicoRuby here and wants its licence to be where it is
FileUtils.cp("#{own}/../../picoruby-qr_image/lib/quirc/LICENSE", "#{to}/quirc-LICENSE")
