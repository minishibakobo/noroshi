require "open3"
require "rbconfig"
require "tmpdir"

BUILDS = {
  "host" => { config: "host.rb", bin: "build/host/host/bin/picoruby", native: false },
  "host32" => { config: "host32.rb", bin: "build/host32/host32/bin/picoruby", native: false },
  "native" => { config: "host.rb", bin: "build/native/host/bin/picoruby", native: true },
  "native32" => { config: "host32.rb", bin: "build/native32/host32/bin/picoruby", native: true }
}.freeze

# The gems with a kernel.
KERNEL_GEMS = %w[hdlc fsk ook morse light nrzi ax25 ish zmodem convolutional_code reed_solomon qr t4].freeze

def picoruby_root = ENV.fetch("PICORUBY_ROOT") { abort "PICORUBY_ROOT names no PicoRuby checkout" }

namespace :build do
  BUILDS.each do |name, build|
    desc "Build PicoRuby with the gems (#{name})"
    task name do
      env = { "MRUBY_CONFIG" => "#{__dir__}/build_config/#{build[:config]}", "MRUBY_BUILD_DIR" => "#{__dir__}/build/#{name}",
              "NOROSHI_NATIVE" => build[:native] ? "1" : "0" }
      sh env, "rake", "-m", "-j4", chdir: picoruby_root
    end
  end
end

namespace :test do
  BUILDS.each do |name, build|
    desc "Run the tests of the gems and of noroshi (#{name})"
    task name do
      sh({ "RUBY" => "#{__dir__}/#{build[:bin]}" }, RbConfig.ruby, "-I", "#{picoruby_root}/mrbgems/picoruby-picotest/mrblib",
         "#{__dir__}/test/run.rb", name)
    end
  end

  desc "Compare the gems with other programs"
  task(:others) { sh({ "RUBY" => "#{__dir__}/#{BUILDS['host'][:bin]}" }, RbConfig.ruby, "#{__dir__}/test/others.rb") }
end

desc "Check the signatures in sig/ against the gems, with the rbs of CRuby"
task :types do
  sh "rbs", *%w[hdlc fsk wav ook morse light nrzi ax25 ish zmodem convolutional_code reed_solomon fragment sequence qr qr_image t4 bit_sim sound_sim light_sim fm_sim picture_sim].flat_map { |name| ["-I", "#{__dir__}/picoruby-#{name}/sig"] }, "validate"
  sh RbConfig.ruby, "-W0", "-Kn", "#{__dir__}/test/types.rb"
end

namespace :web do
  out = "#{__dir__}/build/web"

  desc "Build the page that sends text by sound and by QR codes, with emcc of Emscripten 7.0.0: build/web, and one file of it all"
  task :build do
    rm_rf out, verbose: false
    mkdir_p out, verbose: false
    sh({ "MRUBY_CONFIG" => "#{__dir__}/build_config/wasm.rb", "MRUBY_BUILD_DIR" => "#{__dir__}/build/wasm", "NOROSHI_NATIVE" => "0" },
       "rake", "-m", "-j4", chdir: picoruby_root, out: "#{__dir__}/build/wasm.log")
    cp Dir["#{__dir__}/web/{,speed/}*.{html,js,rb}"] + Dir["#{__dir__}/build/wasm/wasm/bin/picoruby.{js,wasm}"], out, verbose: false
    %w[noroshi.html noroshi_speed.html].each do |file|
      sh RbConfig.ruby, "#{__dir__}/web/one_file.rb", out, file, verbose: false
      cp "#{out}/#{file}", "#{__dir__}/web/dist", verbose: false
    end
    sh RbConfig.ruby, "#{__dir__}/web/extension/build.rb", out, "#{__dir__}/web/dist/extension", verbose: false
  end

  desc "Try the page in Chromium: one speaks and another hears it, and one shows what the camera of another sees. Needs the host build, playwright and python3"
  task :test do
    sh "node", "#{__dir__}/test/web_screen.js", out
    %w[web.js web_qr.js web_bad.js].each { |file| sh "node", "#{__dir__}/test/#{file}", out, "#{__dir__}/#{BUILDS['host'][:bin]}" }
  end

  # with the Python of Ubuntu 24.04, which has the bindings of python3-gi
  desc "Try the page in WebKit, which Safari is made of. Needs WebKitGTK 4.1, its introspection, and xvfb"
  task :webkit do
    sh({ "LIBGL_ALWAYS_SOFTWARE" => "1", "WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS" => "1", "PATH" => "/usr/bin:/bin" },
       "dbus-run-session", "xvfb-run", "-a", "/usr/bin/python3.12", "#{__dir__}/test/webkit.py", out)
  end

  desc "Serve the page on http://localhost:8080, and without a microphone to the network"
  task :serve do
    sh "python3", "-m", "http.server", "8080", "--directory", out
  end
end

namespace :meet do
  try = ->(mode, *before) { sh(*before, "node", "#{__dir__}/test/meet.js", "#{__dir__}/web/dist/extension", "#{__dir__}/build/web", mode) }

  desc "Try the extension and a shared tab in a call between two pages of the test, in Chromium. Needs playwright and xvfb"
  task(:test) { try.("check", "xvfb-run", "-a") }

  desc "Count the texts that arrive through such a call as it gets narrower"
  task(:quality) { try.("quality") }

  desc "Measure how many bytes a second such a call carries. What is in build/bench/call.jsonl is not measured again. Needs the native build"
  task :speed do
    mkdir_p "#{__dir__}/build/bench", verbose: false
    file = "#{__dir__}/build/bench/call.jsonl"
    sh "node", "#{__dir__}/bench/call.js", "#{__dir__}/web/dist/extension", "#{__dir__}/build/web", "#{__dir__}/#{BUILDS['native'][:bin]}", file
    sh RbConfig.ruby, "#{__dir__}/bench/call_table.rb", file
  end

  desc "Let such a call run for MINUTES, 5 without it, and see that the memory does not grow"
  task(:load) { try.("load") }
end

# Builds the libmruby.a of an ESP32-S3 and links it with a main that starts the VM. What ESP-IDF would
# bring stays undefined.
def esp32s3(name, native)
  out = "#{__dir__}/build/#{name}"
  sh({ "MRUBY_CONFIG" => "#{__dir__}/build_config/esp32s3.rb", "MRUBY_BUILD_DIR" => out, "NOROSHI_NATIVE" => native },
     "rake", "-m", "-j4", chdir: picoruby_root, out: "#{out}.log")
  File.write("#{out}/main.c", "void *mrb_open(void);\nint main(void) { return mrb_open() != 0; }\n")
  sh "xtensa-esp32s3-elf-gcc", "-mlongcalls", "-Os", "#{out}/main.c", *Dir["#{out}/esp32s3/lib/lib{mruby,spinel_newlib}.a"], "-lm",
     "-nostartfiles", "-Wl,-e,main,-u,main,--gc-sections,--unresolved-symbols=ignore-all", "-o", "#{out}/size.elf", out: "#{out}.ld.log", err: %i[child out]
  "#{out}/size.elf"
end

desc "Measure what the compiled kernels add to each build, and to an ESP32-S3 if its compiler is there"
task :size do
  mkdir_p "#{__dir__}/build", verbose: false
  sizes = [["64 bits", "", BUILDS["host"][:bin], BUILDS["native"][:bin]],
           ["32 bits", "", BUILDS["host32"][:bin], BUILDS["native32"][:bin]]]
  if system("which", "xtensa-esp32s3-elf-gcc", out: File::NULL)
    sizes << ["ESP32-S3, without IDF", "xtensa-esp32s3-elf-", esp32s3("esp32s3", "0"), esp32s3("esp32s3_native", "1")]
  else
    puts "no xtensa-esp32s3-elf-gcc in PATH: the ESP32-S3 is left out"
  end
  sizes.each { |size| sh RbConfig.ruby, "#{__dir__}/test/size.rb", *size, verbose: false }
end

desc "Call compiled kernels from two threads at once: from two sets, which is fine, and from one, which is not"
task :threads do
  out = "#{__dir__}/build/threads"
  mkdir_p out, verbose: false
  sh({ "MRUBY_CONFIG" => "#{__dir__}/build_config/host.rb", "MRUBY_BUILD_DIR" => out, "NOROSHI_NATIVE" => "1", "KERNELS" => "fsk,ish+ish" },
     "rake", "-m", "-j4", chdir: picoruby_root, out: "#{out}.log", err: %i[child out])
  sets = %w[kernels_native kernels_native2].map { |set| "#{out}/host/mrbgems/picoruby-#{set}" }
  # the VM is not there and is not called
  sh "gcc", "-O2", "-pthread", "#{__dir__}/test/threads.c", *sets.map { |set| "-I#{set}/gen/include" },
     *sets.map { |set| "#{set}/#{File.basename(set).delete_prefix('picoruby-')}_sealed.o" },
     "-lm", "-lcrypt", "-Wl,--gc-sections,--unresolved-symbols=ignore-all", "-o", "#{out}/threads", err: "#{out}.ld.log"
  %w[apart locked].each { |way| sh "#{out}/threads", way, "2000", verbose: false }
  # each try ends in a crash, in a wrong answer, or in luck
  puts "from one set at the same time, which is not allowed:"
  ends = Array.new(10) do
    _, status = Open3.capture2e("timeout", "20", "#{out}/threads", "together", "300")
    status.signaled? || status.exitstatus.to_i > 1 ? "crashed or stuck" : (status.success? ? "nothing seen" : "wrong answers")
  end
  puts ends.tally.map { |what, times| "  #{what}: #{times} of 10" }
  abort "it went well each time, so this shows nothing" if ends.uniq == ["nothing seen"]
end

desc "Run the gems on emulated RP2040s, two of them joined by a UART and by a wire. $PICO_SDK_PATH is a pico-sdk"
task :rp2040 do
  abort "PICO_SDK_PATH names no pico-sdk" unless ENV["PICO_SDK_PATH"]
  here = "#{__dir__}/emulator/rp2040"
  out = "#{__dir__}/build/rp2040"
  js = "#{out}/js"
  unless File.exist?("#{js}/bootrom.mjs")
    mkdir_p js, verbose: false
    cp "#{here}/package.json", js
    sh "npm", "install", "--silent", chdir: js
    sh "git", "clone", "-q", "--depth", "1", "--branch", "v1.4.4", "https://github.com/wokwi/rp2040js", "#{js}/source"
    # the boot ROM of the chip, which its demo has as TypeScript
    File.write("#{js}/bootrom.mjs", File.read("#{js}/source/demo/bootrom.ts").gsub(/:\s*Uint32Array/, ""))
  end
  { "ruby" => "0", "native" => "1" }.each do |kind, native|
    sh "#{here}/build.sh", "#{kind}-link", "hdlc,ook,morse", native, "0", verbose: false
    sh "#{here}/build.sh", "#{kind}-all", KERNEL_GEMS.join(","), native, "0", verbose: false
    sh "node", "#{here}/harness.mjs", "one", "#{out}/#{kind}-all/fw.bin", "hdlc_bits", "loop_hdlc", "loop_ook", "loop_morse", "loop_fsk"
    %w[uart ook morse].each { |way| sh "node", "#{here}/harness.mjs", way, "#{out}/#{kind}-link/fw.bin" }
  end
end

desc "Time a second of sound on each build"
task :bench do
  BUILDS.each { |name, build| sh "#{__dir__}/#{build[:bin]}", "#{__dir__}/bench/receive.rb", name }
end

namespace :bench do
  desc "Time a picture with a QR code on each build"
  task(:picture) { BUILDS.each { |name, build| sh "#{__dir__}/#{build[:bin]}", "#{__dir__}/bench/picture.rb", name, verbose: false } }
end

desc "Read QR codes from PICTURES pictures in one process, and see that its memory does not grow"
task :load do
  %w[host native32].each { |name| sh "#{__dir__}/#{BUILDS[name][:bin]}", "#{__dir__}/test/load.rb", ENV["PICTURES"] || "5000", verbose: false }
end

# The rows that +script+ prints, run in 4 parts at a time on the native build after the gems' joins.
def rows_of(script, *more)
  Dir.mktmpdir do |dir|
    files = ["lib/noroshi.rb", *Dir["protocols/*.rb"].sort, "test/links.rb", *more, script]
    File.binwrite("#{dir}/rows.rb", files.map { |file| File.binread("#{__dir__}/#{file}") }.join("\n"))
    outputs = Array.new(4) do |i|
      IO.popen(["#{__dir__}/#{BUILDS['native'][:bin]}", "#{dir}/rows.rb", i.to_s, "4"], external_encoding: "UTF-8")
    end
    rows = outputs.flat_map { |io| io.read.lines.tap { io.close; abort "#{script} failed" unless $?.success? } }
    rows.sort_by { |row| row.split(" | ")[1].to_i }
  end
end

desc "Count the messages that arrive through worse and worse ways, on the native build"
task(:conditions) { puts rows_of("test/conditions.rb") }

desc "Count the messages that arrive with FLIP, DROP and EXTRA errors in 10000 bits, or with a row of rates"
task(:errors) { puts rows_of("test/errors.rb") }

desc "Count the documents that arrive with and without codes that correct errors, on the native build"
task(:fec) { puts rows_of("test/fec.rb") }

desc "Count the messages of four stations on one way that arrive, with and without listening first, on the native build"
task(:collision) { puts rows_of("test/collision.rb", "poc/app.rb") }

desc "Time a document that is sent again in whole or in the pieces that are missing, on the native build"
task(:resend) { puts rows_of("test/resend.rb", "poc/app.rb") }

desc "Count the QR codes that are read from worse and worse pictures of a camera, on the native build"
task(:pictures) { puts rows_of("test/pictures.rb") }

desc "Send QR codes as pictures through bad ways, on the native build, and count those that zbarimg reads"
task :fax do
  abort "zbarimg is not in PATH" unless system("which", "zbarimg", out: File::NULL)
  Dir.mktmpdir do |dir|
    files = ["lib/noroshi.rb", *Dir["protocols/*.rb"].sort, "test/links.rb", "test/fax.rb"]
    File.binwrite("#{dir}/fax.rb", files.map { |file| File.binread("#{__dir__}/#{file}") }.join("\n"))
    outputs = Array.new(4) do |i|
      IO.popen(["#{__dir__}/#{BUILDS['native'][:bin]}", "#{dir}/fax.rb", dir, i.to_s, "4"], external_encoding: "UTF-8")
    end
    ways = outputs.flat_map { |io| io.read.lines.tap { io.close; abort "fax.rb failed" unless $?.success? } }
    count = Integer(ENV["COUNT"] || 20)
    table = ways.map { |way| way.chomp.split(" | ") }.group_by { |way| way[0].to_i }.sort.map do |i, same|
      cells = same.sort_by { |way| way[2].to_i }.map do |_, _, repeat, all, damaged, lost, _|
        read = wrong = 0
        Dir["#{dir}/#{i}-#{repeat}-*[0-9]"].each do |path|
          # 15 for each dot of the code is a multiple of all repeats
          rows = File.binread(path).scan(/.{37}/mn).map { |row| "#{row.gsub("\1") { '1' * 15 }.gsub("\0") { '0' * 15 }}\n" * (15 / repeat.to_i) }
          File.binwrite("#{path}.pbm", "P1\n#{37 * 15} #{rows.sum { |row| row.count("\n") }}\n#{rows.join}")
          got = IO.popen(["zbarimg", "-q", "--raw", "-Sdisable", "-Sqrcode.enable", "#{path}.pbm"], err: File::NULL, &:read).chomp
          got == File.read("#{path}.txt") ? read += 1 : (wrong += 1 unless got.empty?)
        end
        "#{read}/#{count}（#{format('%.1f', 100.0 * (damaged.to_i + lost.to_i.abs) / all.to_i)}%）#{"、誤#{wrong}" if wrong > 0}"
      end
      "| #{same[0][1]} | #{cells.join(' | ')} |"
    end
    puts table, "| 送る時間 | #{ways.first(3).map { |way| way.chomp.split(' | ') }.sort_by { |way| way[2].to_i }.map { |way| "#{way[6]}秒" }.join(' | ')} |"
  end
end

desc "Change the Ruby of each gem one place at a time and see that its tests notice: rake mutation[hdlc]"
task :mutation, [:name] do |_, arguments|
  names = arguments[:name] ? [arguments[:name], *arguments.extras] : %w[hdlc wav ook morse light nrzi ax25 ish zmodem convolutional_code reed_solomon fragment sequence qr qr_image t4 bit_sim sound_sim light_sim fm_sim picture_sim fsk]
  sh({ "RUBY" => "#{__dir__}/#{BUILDS['host'][:bin]}" }, RbConfig.ruby, "-Ku", "-I",
     "#{picoruby_root}/mrbgems/picoruby-picotest/mrblib", "#{__dir__}/test/mutation.rb", *names)
end

desc "Let two PicoRuby processes talk through imitated sound and light"
task(:poc) { sh({ "RUBY" => "#{__dir__}/#{BUILDS['host'][:bin]}" }, RbConfig.ruby, "-Ku", "#{__dir__}/poc/run.rb") }

desc "Let three stations pass posts on to each other over TCP on this computer"
task(:board) { sh({ "RUBY" => "#{__dir__}/#{BUILDS['host'][:bin]}" }, RbConfig.ruby, "-Ku", "#{__dir__}/poc/board_run.rb") }

desc "Let two PicoRuby processes send files with ZMODEM and ish, over TCP and pseudo terminals"
task(:files) { sh({ "RUBY" => "#{__dir__}/#{BUILDS['host'][:bin]}" }, RbConfig.ruby, "-Ku", "#{__dir__}/poc/files_run.rb") }
