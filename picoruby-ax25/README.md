# picoruby-ax25

AX.25 UI frames, the frames without a connection of amateur packet radio, for PicoRuby (mruby VM): what is said, by whom
and to whom, to bytes and back.

It depends on no other gem. Flags, bit stuffing and the check value are not part of it, nor are connections and repeating.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-ax25'
```

## Usage

```ruby
encoder = AX25::Encoder.new(source: "N0CALL-1", destination: "NOROSI", path: ["WIDE1-1"])
bytes = encoder.encode("hello")

frame = AX25::Decoder.new.decode(bytes)
frame.source        # => "N0CALL-1"
frame.destination   # => "NOROSI"
frame.path          # => ["WIDE1-1"]
frame.info          # => "hello"
```

- `AX25::Encoder.new(source:, destination:, path: [])`: an address is 1 to 6 capitals and digits, with an SSID of `-1` to
  `-15` or without one, which is 0. `path` has up to 8 repeaters. Anything else raises `ArgumentError`.
- `encode(info)` returns the frame that holds up to 256 bytes.
- `decode(bytes)` returns an `AX25::Frame`, or `nil` if the bytes are no UI frame without a protocol above. A repeater that
  has sent the frame on ends with a `*`.

`N0CALL` is no call sign, as its name says. To transmit you need a licence and a call sign of your own.

## License

MIT
