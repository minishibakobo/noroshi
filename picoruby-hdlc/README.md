# picoruby-hdlc

HDLC framing for PicoRuby (mruby VM): bytes to bits and back, with the flag, bit stuffing and CRC-16/X-25.

It has no address, no control field and no retransmission. It depends on no other gem.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-hdlc'
```

## Usage

```ruby
encoder = HDLC::Encoder.new
bits = encoder.encode("hello")

decoder = HDLC::Decoder.new
decoder.decode(bits)   # => ["hello"]
decoder.dropped        # => 0
```

- `HDLC::Encoder.new(head: 4, tail: 2)` puts `head` flags before each frame and `tail` after it.
- `encode(message)` returns the bits of one frame. It raises `ArgumentError` for an empty message.
- `HDLC::Decoder.new(max_size: 256, repair: false)` takes messages of up to `max_size` bytes.
- `decode(bits)` takes the next bits, cut anywhere, and returns an Array of the messages that ended in them: none, one or
  more.
- `dropped` is the number of broken frames so far: a wrong check value, a length that is no whole number of bytes, a
  message over `max_size`, or seven or more 1s in a row.
- `repaired` is the number of frames corrected so far.

With `repair: true` the decoder corrects frames of up to 4000 bytes in which one bit has flipped. The price: **of the 16-byte
frames that are broken in another way, about one in 450 becomes a wrong message** instead of one in 65536, and more of longer
ones. Use it only where something above checks the data again.

A String of bits has one byte for each bit, 0 or 1. Each byte of the message goes least significant bit first, and
the check value after it, low byte first.

## License

MIT
