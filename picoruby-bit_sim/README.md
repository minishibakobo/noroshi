# picoruby-bit_sim

Wrong, missing and extra bits at a given rate, for tests. For PicoRuby (mruby VM).

It depends on no other gem, and no other gem needs it: only tests use it. The same seed gives the same errors.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-bit_sim'
```

## Usage

```ruby
path = BitSim::Path.new(flip: 20, drop: 5, extra: 5)
arrived = path.pass(bits)
path.flipped
```

- `BitSim::Path.new(flip: 0, drop: 0, extra: 0, seed: 1)`: out of 10000 bits, `flip` are turned over, `drop` are missing
  and `extra` random ones are added.
- `pass(bits)` returns the next bits as they arrive. Bits cut anywhere have the same errors.
- `flipped`, `dropped` and `added` count the errors made so far.

A String of bits has one byte for each bit, 0 or 1.

## License

MIT
