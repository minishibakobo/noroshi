# picoruby-convolutional_code

A convolutional code of rate 1/2 for PicoRuby (mruby VM): twice as many bits, of which some may turn over on the way. The
decoder is that of Viterbi, for bits without a measure of how sure they are.

It depends on no other gem.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-convolutional_code'
```

## Usage

```ruby
sent = ConvolutionalCode::Encoder.new.encode(bits)

decoder = ConvolutionalCode::Decoder.new
bits = decoder.decode(sent)   # piece by piece
bits << decoder.finish
```

- `ConvolutionalCode::Encoder.new(constraint: 7, polynomials: [0o171, 0o133])`: each bit sent depends on the last
  `constraint` bits, 3 to 7. The highest bit of a polynomial stands for the newest one.
- `encode(bits)` returns two bits for each, and for the `constraint - 1` 0s it puts after them.
- `ConvolutionalCode::Decoder.new(constraint: 7, polynomials: [0o171, 0o133], skip: 0)` needs the same settings.
- `decode(bits)` takes the next bits, cut anywhere, and returns the most likely ones that were encoded. They come up to 96
  behind.
- `finish` returns those that are held back, with the 0s of the encoder, and begins anew.

A String of bits has one byte for each bit, 0 or 1. The decoder keeps 840 bytes, however long the input is.

A receiver that does not know which bit is the first of two needs two decoders, one of them with `skip: 1`, and a check
value to tell which one is right. That also helps after a bit was lost: from there on the other one is right.

With the settings above, four wrong bits close together are corrected, and of random ones 1% hardly ever stay and 3%
seldom. The first and last dozen of bits are less safe. A lost bit or a long run of wrong ones is not corrected.

## License

MIT
