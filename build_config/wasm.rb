require_relative "gems"

# PicoRuby for a browser, with the gems of noroshi: picoruby-wasm.rb of PicoRuby, less what web/ does
# not need.
MRuby::CrossBuild.new("wasm") do |conf|
  conf.toolchain :clang
  conf.ports :posix
  conf.cc.defines.concat(%w[PICORB_PLATFORM_POSIX PICORB_PLATFORM_WASM MRB_TICK_UNIT=4 MRB_TIMESLICE_TICK_COUNT=1 MRB_32BIT
                            MRB_INT32 MRB_WORD_BOXING MRB_UTF8_STRING MRB_STR_LENGTH_MAX=0 MRB_METHOD_CACHE_SIZE=1024])
  conf.cc.command = "emcc"
  conf.linker.command = "emcc"
  conf.archiver.command = "emar"
  # setjmp and longjmp by the exceptions of WebAssembly, in every object of the build
  conf.cc.flags << "-fwasm-exceptions"
  conf.picoruby(alloc_estalloc: false)
  conf.gembox "mruby-posix"
  conf.gem core: "picoruby-base64"
  mruby_gems = "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems"
  %w[bigint kernel-ext string-ext array-ext error sprintf numeric-ext].each { |name| conf.gem gemdir: "#{mruby_gems}/mruby-#{name}" }
  conf.gem core: "picoruby-wasm"
  many_shapes(conf)
  add_noroshi(conf)
end
