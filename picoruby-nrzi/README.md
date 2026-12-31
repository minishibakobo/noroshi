# picoruby-nrzi

The line code NRZI for PicoRuby (mruby VM): a 0 changes the level and a 1 keeps it.

It depends on no other gem.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-nrzi'
```

## Usage

```ruby
levels = NRZI::Encoder.new.encode(bits)
bits = NRZI::Decoder.new.decode(levels)
```

- `encode(bits)` returns the levels. The next bits go on from the last level.
- `decode(levels)` takes the next levels, cut anywhere, and returns their bits.

A String of bits or of levels has one byte for each, 0 or 1. The first bit read may be wrong, as the level before it is not
known. All levels turned over give the same bits, so it does not matter which of two tones is which. A wrong level makes
two wrong bits.

## License

MIT
