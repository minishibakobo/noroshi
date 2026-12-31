# Cross build of libmruby.a for an RP2040 (Cortex-M0+), cut down from
# picoruby's build_config/r2p2-picoruby-pico2.rb to the VM and noroshi.
#   VARIANT=name GEMS=hdlc,ook,morse [NOROSHI_NATIVE=1] [COMPILER=1] rake
NOROSHI = ENV.fetch("NOROSHI")
GEMS = ENV.fetch("GEMS", "").split(",")
NATIVE = ENV["NOROSHI_NATIVE"] == "1" && !GEMS.empty?
require "#{NOROSHI}/spinel/kernels" if NATIVE

MRuby::CrossBuild.new("rp2040-#{ENV.fetch('VARIANT')}") do |conf|
  conf.toolchain("gcc")

  conf.cc.command = "arm-none-eabi-gcc"
  conf.linker.command = "arm-none-eabi-ld"
  conf.archiver.command = "arm-none-eabi-ar"
  conf.cc.host_command = "gcc"

  conf.cc.defines.concat(%w[PICORB_PLATFORM_RP2 MRB_TICK_UNIT=1 MRB_TIMESLICE_TICK_COUNT=10 MRB_UTF8_STRING
                            MRB_INT32 MRB_WORD_BOXING MRB_32BIT MRB_USE_CUSTOM_RO_DATA_P MRB_LINK_TIME_RO_DATA_P
                            NO_CLOCK_GETTIME=1 MRB_USE_C_STACK_CHECK
                            PM_ARENA_INITIAL_SIZE=2048 PM_CONSTANT_POOL_MIN_CAPACITY=128])

  conf.cc.flags.flatten!
  conf.cc.flags.concat(%w[-mcpu=cortex-m0plus -mthumb -fno-strict-aliasing -fno-unroll-loops -fshort-enums
                          -Wall -Wno-format -Wno-unused-function -ffunction-sections -fdata-sections])

  conf.picoruby

  # String#<< and the rest of what the gems use beyond the core (host32 and the CoreS3 build have it too).
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-string-ext"

  # Compile Ruby on the device, as R2P2's shell and eval need.
  conf.gem core: "mruby-compiler" if ENV["COMPILER"] == "1"

  GEMS.each do |name|
    conf.gem(gemdir: "#{NOROSHI}/picoruby-#{name}") do |spec|
      spec.rbfiles.reject! { |file| File.basename(file) == "#{name}_kernel.rb" } if NATIVE
    end
  end
  Kernels.add(conf, GEMS) if NATIVE
end
