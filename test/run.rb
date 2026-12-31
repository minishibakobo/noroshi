# Runs the tests of the gems and of noroshi on the PicoRuby in $RUBY: run.rb BUILD [NAME]
require "picotest"
require "tmpdir"

build, only = ARGV
Dir.chdir(File.expand_path("..", __dir__))
errors = 0
Dir.mktmpdir do |dir|
  suite = lambda do |path, files|
    files = files.select { |file| only.nil? || file.include?(only) }.map { |file| File.expand_path(file) }
    prelude = "#{dir}/prelude.rb"
    File.write(prelude, "WORK = #{dir.dump}\n" + path.map { |file| File.read(file) }.join("\n"))
    errors += Picotest::Runner.new(Dir.pwd, entries: files, tmpdir: dir, load_files: [prelude]).run unless files.empty?
  end

  suite.(%w[], Dir["picoruby-*/test/*_test.rb"].sort)
  suite.(["lib/noroshi.rb", "test/links.rb", *Dir["protocols/*.rb"].sort], ["test/protocol_test.rb", "test/link_test.rb", "test/error_test.rb", "test/ish_loss_test.rb", "test/fec_test.rb", "test/task_test.rb", "test/picture_test.rb", "test/camera_test.rb"])
  suite.(["poc/app.rb"], ["test/listen_test.rb"])
  suite.(["web/codes.rb"], ["test/codes_test.rb"])
  if build.start_with?("native")
    kernels = %w[HDLC FSK OOK Morse Light NRZI AX25 Ish Zmodem ConvolutionalCode ReedSolomon QR T4].map do |name|
      file = name == "ConvolutionalCode" ? "convolutional_code" : (name == "ReedSolomon" ? "reed_solomon" : name.downcase)
      source = File.read("picoruby-#{file}/mrblib/#{file}_kernel.rb")
      "#{dir}/#{name}.rb".tap { |file| File.write(file, source.sub("module #{name}Kernel", "module Ruby#{name}Kernel")) }
    end
    suite.(kernels, ["test/kernel_test.rb"])
  end
end
exit 1 if errors > 0
