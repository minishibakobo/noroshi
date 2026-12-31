# picoruby-reed_solomon

Reed-Solomon codes for PicoRuby (mruby VM): bytes with some more that make up for lost or wrong ones.

It depends on no other gem.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-reed_solomon'
```

## Usage

```ruby
encoder = ReedSolomon::Encoder.new(data: 8, check: 2)
bytes = encoder.encode("a document of 32 bytes, in parts")   # 40 bytes, 10 parts of 4

decoder = ReedSolomon::Decoder.new(data: 8, check: 2)
decoder.decode(bytes)                  # one wrong part
decoder.decode(bytes, [4, 5, 6, 7])    # what is at these places is known to be wrong
```

- `ReedSolomon::Encoder.new(data:, check:, polynomial: 0x11D, first_root: 1)`: bytes are cut into `data` equal parts, and
  `check` parts more are made, 255 in all at most. The bytes at the same place of all parts are a word of the code, so a
  part that is lost whole costs each word one byte. With parts of one byte this is the usual code over one block.
- `encode(bytes)` takes a multiple of `data` bytes and returns them with the check parts after them.
- `decode(bytes, lost = [])` returns what was encoded, or `nil` if there are too many errors. In each word it makes up for
  `check` bytes at places in `lost`, or for half as many at unknown ones: two of the former count as one of the latter.
- `polynomial` makes the field of 256 elements, and `first_root` is the first power of 2 that is a root.

If as many places are lost as there are check parts, one more error gives wrong bytes that cannot be noticed. Put a check value
into the data.

## License

MIT
