# picoruby-wav

WAV files for PicoRuby (mruby VM): 16-bit mono PCM, read and written in pieces.

It depends on no other gem.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-wav'
```

## Usage

```ruby
File.open("hello.wav", "wb") do |file|
  wav = WAV::Writer.new(file, sample_rate: 8000)
  wav.write(pcm)
  wav.close
end

File.open("hello.wav", "rb") do |file|
  wav = WAV::Reader.new(file)
  while pcm = wav.read(512)
    # wav.sample_rate
  end
end
```

- `WAV::Writer.new(io, sample_rate:)` writes the header to `io`, which needs `write` and `seek` and is at its start.
- `write(pcm)` appends samples and returns the bytes written.
- `close` writes the sizes into the header. It leaves `io` open.
- `WAV::Reader.new(io)` reads up to the first sample from `io`, which needs `read`. It skips the chunks it does not know.
- `read(samples)` returns up to that many samples, and `nil` after the last one. A file cut short gives the samples it has.

A String of PCM has signed 16-bit little-endian samples of one channel. Any other format raises `WAV::FormatError`, whose
message names the format found. Nothing is converted.

## License

MIT
