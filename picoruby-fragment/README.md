# picoruby-fragment

Numbered pieces for PicoRuby (mruby VM): bytes cut into pieces, put together again in any order, and which of them are
missing.

It depends on no other gem. It asks for nothing to be sent again.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-fragment'
```

## Usage

```ruby
pieces = Fragment::Splitter.new(size: 16).split(bytes)

joiner = Fragment::Joiner.new
pieces.each { |piece| bytes = joiner.join(piece) }
```

- `Fragment::Splitter.new(size:)` makes pieces of `size` bytes and 3 before them: the number of the message, which
  goes round after 255, that of the piece, and how many there are.
- `split(bytes)` returns the pieces, 1 to 255.
- `join(piece)` returns the bytes once none is missing, and `nil` before. A piece of another message begins that one.
- `missing` has the numbers of the pieces that have not come, `incomplete` the bytes with 0s in their place, and `lost`
  the places of these 0s, as `ReedSolomon::Decoder#decode` takes them.

A piece has no check value, so pass only pieces that something else has checked, such as HDLC.

## License

MIT
