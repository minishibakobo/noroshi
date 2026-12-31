require_relative "gems"

# The libmruby.a of a CoreS3, to measure: the flags of R2P2-ESP32, less the gems whose ports need
# ESP-IDF. It does not run.
MRuby::CrossBuild.new("esp32s3") do |conf|
  conf.toolchain("gcc")
  conf.cc.command = "xtensa-esp32s3-elf-gcc"
  conf.linker.command = "xtensa-esp32s3-elf-ld"
  conf.archiver.command = "xtensa-esp32s3-elf-ar"
  conf.cc.host_command = "gcc"
  conf.cc.flags.concat(%w[-Wall -Wno-format -Wno-unused-function -Wno-maybe-uninitialized -mlongcalls])
  conf.cc.defines.concat(%w[MRB_TICK_UNIT=10 MRB_TIMESLICE_TICK_COUNT=1 MRBC_CONVERT_CRLF=1 MRB_UTF8_STRING MRB_INT32
                            MRB_WORD_BOXING MRB_32BIT PICORB_ALLOC_ESTALLOC PICORB_ALLOC_ALIGN=8 NDEBUG
                            PICORB_PLATFORM_ESP32 PM_ARENA_INITIAL_SIZE=2048 PM_CONSTANT_POOL_MIN_CAPACITY=128])
  conf.picoruby
  mruby_gems = "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems"
  conf.gem gemdir: "#{mruby_gems}/mruby-bigint"
  conf.gembox "minimum"
  %w[kernel-ext string-ext array-ext objectspace metaprog error sprintf math].each do |name|
    conf.gem gemdir: "#{mruby_gems}/mruby-#{name}"
  end
  add_noroshi(conf)
end
