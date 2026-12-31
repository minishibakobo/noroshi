$LOAD_PATH.unshift("#{ENV.fetch('SPINEL_MRBGEM_DIR')}/lib") unless $LOAD_PATH.include?("#{ENV.fetch('SPINEL_MRBGEM_DIR')}/lib")
require "fileutils"
require "spinel_mrbgem"

# Compiles the kernels that a build wants in one run of spinel, so that they share its runtime. Only
# what puts a build together knows which ones go together: the gems and their kernels do not.
#
# The runtime holds its heap and its exceptions once, so one kernel of a set runs at a time: never two
# from two cores, from two tasks of FreeRTOS, or from an interrupt. The Tasks of one VM take turns and
# are fine.
module Kernels
  # The module of each gem's kernel, and those of its functions that the gem's classes call.
  ALL = {
    "hdlc" => ["HDLCKernel", %w[crc encode init step dropped repaired size_at]],
    "fsk" => ["FSKKernel", %w[modulate init step carrier?]],
    "ook" => ["OOKKernel", %w[modulate init step]],
    "morse" => ["MorseKernel", %w[unknown encode init step]],
    "light" => ["LightKernel", %w[init reading step time_at]],
    "nrzi" => ["NRZIKernel", %w[encode decode]],
    "ax25" => ["AX25Kernel", %w[address? encode header info]],
    "ish" => ["IshKernel", %w[head blocks crc init step finish file_name file_size phase]],
    "zmodem" => ["ZmodemKernel", %w[hex_header header data init step]],
    "convolutional_code" => ["ConvolutionalCodeKernel", %w[encode init step finish]],
    "reed_solomon" => ["ReedSolomonKernel", %w[encode decode]],
    "qr" => ["QRKernel", %w[capacity encode decode]],
    "t4" => ["T4Kernel", %w[marks encode init step]]
  }.freeze

  ROOT = File.expand_path("..", __dir__)

  module_function

  # Adds a gem picoruby-+set+ to the build +conf+ with the kernels of the gems +names+. A build may
  # have several sets with a runtime each; a kernel belongs to one.
  def add(conf, names, set: "kernels_native")
    unknown = names - ALL.keys
    raise ArgumentError, "no kernels of #{unknown.join(', ')}" unless unknown.empty?

    dir = "#{conf.build_dir}/kernels/picoruby-#{set}"
    FileUtils.mkdir_p("#{dir}/src")
    write("#{dir}/all.rb", names.map { |name| "require_relative #{path(name, dir).dump}\n" }.join)
    write("#{dir}/mrblib/#{set}.rb", names.map { |name| "module #{ALL[name][0]}\nend\n" }.join)
    write("#{dir}/mrbgem.rake", <<~RUBY)
      MRuby::Gem::Specification.new("picoruby-#{set}") do |spec|
        spec.license = "MIT"
        spec.author = "bash0C7"
        spec.summary = "Kernels of noroshi, compiled by spinel with one runtime"
        SpinelMrbgem::Mrbgem.setup(spec, kernel: "\#{__dir__}/all.rb", name: "#{set}",
                                   entries: #{entries(names).inspect})
      end
    RUBY
    conf.gem gemdir: dir
  end

  def entries(names) = names.flat_map { |name| ALL[name][1].map { |function| "#{ALL[name][0]}.#{function}" } }

  # The path of the kernel of the gem +name+ from +dir+.
  def path(name, dir)
    Pathname.new("#{ROOT}/picoruby-#{name}/mrblib/#{name}_kernel.rb").relative_path_from(Pathname.new(dir)).to_s
  end

  # Leaves a file that is the same already as it is, so that nothing is built again for it.
  def write(file, text)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text) unless File.exist?(file) && File.read(file) == text
  end
end
