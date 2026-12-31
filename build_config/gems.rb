NOROSHI = File.expand_path("..", __dir__)
KERNEL_GEMS = %w[hdlc fsk ook morse light nrzi ax25 ish zmodem convolutional_code reed_solomon qr t4].freeze

# The sets of kernels that spinel compiles, in place of the Ruby ones: with NOROSHI_NATIVE=1 all in one
# set, or those that KERNELS names. A comma goes between two of a set and a + between two sets.
KERNEL_SETS = if ENV["NOROSHI_NATIVE"] == "1"
                (ENV["KERNELS"] || KERNEL_GEMS.join(",")).split("+").map { |set| set.split(",") }
              else
                []
              end.freeze
require_relative "../spinel/kernels" unless KERNEL_SETS.empty?

# Lets picoruby-qr_image see more shapes in a picture than the 254 that suit a microcontroller. A noisy
# or a full one has more, and then no code is found. It takes 2 bytes more for each place.
def many_shapes(conf) = conf.cc.defines << "QUIRC_MAX_REGIONS=10000"

# Adds the gems of noroshi to the build +conf+.
def add_noroshi(conf)
  %w[wav fragment sequence qr_image bit_sim sound_sim light_sim fm_sim picture_sim].each { |name| conf.gem gemdir: "#{NOROSHI}/picoruby-#{name}" }
  KERNEL_GEMS.each do |name|
    conf.gem(gemdir: "#{NOROSHI}/picoruby-#{name}") do |spec|
      spec.rbfiles.reject! { |file| File.basename(file) == "#{name}_kernel.rb" } if KERNEL_SETS.flatten.include?(name)
    end
  end
  KERNEL_SETS.each_with_index do |names, i|
    Kernels.add(conf, names, set: i == 0 ? "kernels_native" : "kernels_native#{i + 1}")
  end
end

# Adds the GPIO and the ADC that picoruby-light is for. Those of this computer do nothing.
def add_peripherals(conf)
  conf.gem core: "picoruby-gpio"
  conf.gem core: "picoruby-adc"
end
