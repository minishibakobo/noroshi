require_relative "gems"

# PicoRuby on this computer, with the gemboxes of a microcontroller.
MRuby::Build.new do |conf|
  conf.toolchain :gcc
  conf.cc.defines.concat(%w[PICORB_PLATFORM_POSIX MRB_TICK_UNIT=4 MRB_TIMESLICE_TICK_COUNT=3
                            MRB_INT64 MRB_NO_BOXING MRB_UTF8_STRING])
  conf.picoruby
  conf.linker.libraries << "ssl" << "crypto"
  conf.gembox "mruby-posix"
  conf.gembox "minimum"
  conf.gembox "core"
  conf.gembox "stdlib"
  conf.gem core: "picoruby-picotest"
  # what poc/files.rb sends files over
  conf.gem core: "picoruby-socket"
  add_peripherals(conf)
  many_shapes(conf)
  add_noroshi(conf)
end
