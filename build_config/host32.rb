require_relative "gems"

# PicoRuby on this computer with the Integer and the gems of a CoreS3: 32 bits, and no mruby-pack,
# mruby-math or mruby-numeric-ext.
MRuby::CrossBuild.new("host32") do |conf|
  conf.toolchain :gcc
  conf.ports :posix
  conf.cc.defines.concat(%w[PICORB_PLATFORM_POSIX MRB_TICK_UNIT=4 MRB_TIMESLICE_TICK_COUNT=3
                            MRB_INT32 MRB_WORD_BOXING MRB_32BIT MRB_UTF8_STRING _TIME_BITS=64 _FILE_OFFSET_BITS=64])
  conf.cc.flags << "-m32"
  conf.linker.flags << "-m32"
  conf.picoruby(alloc_align: 8)
  mruby_gems = "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems"
  conf.gem gemdir: "#{mruby_gems}/mruby-bigint"
  conf.gembox "mruby-posix"
  conf.gembox "minimum"
  conf.gembox "core"
  %w[kernel-ext string-ext array-ext objectspace metaprog error sprintf].each do |name|
    conf.gem gemdir: "#{mruby_gems}/mruby-#{name}"
  end
  conf.gem core: "picoruby-json"
  conf.gem core: "picoruby-picotest"
  add_peripherals(conf)
  add_noroshi(conf)
end
