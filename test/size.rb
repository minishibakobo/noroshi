# Prints what compiled kernels add to PicoRuby, in KB of 1000 bytes: size.rb LABEL NM_PREFIX RUBY NATIVE
# Flash is the code, the constants and the values that data starts with; RAM is the data.
label, prefix, *files = ARGV
ruby, native = files.map do |file|
  text, data, bss = `#{prefix}size #{file}`.lines.last.split.first(3).map(&:to_i)
  abort "no size of #{file}" unless $?.success?
  [text + data, data + bss]
end
puts format("%-24s flash %6.0f -> %6.0f (%+.0f)   RAM %6.0f -> %6.0f (%+.0f)",
            label, *ruby.zip(native).flat_map { |a, b| [a / 1000.0, b / 1000.0, (b - a) / 1000.0] })
