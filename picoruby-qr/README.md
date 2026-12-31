# picoruby-qr

QR codes for PicoRuby (mruby VM): bytes to a square of black and white dots and back.

It depends on no other gem. It draws nothing, which a display, a printer or a fax does, and it finds no code in a picture.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-qr'
```

## Usage

```ruby
encoder = QR::Encoder.new(version: 3)
dots = encoder.encode("https://example.com")

encoder.side.times { |y| puts dots.byteslice(y * encoder.side, encoder.side).bytes.map { |dot| dot == 1 ? "##" : "  " }.join }

QR::Decoder.new.decode(dots)
```

- `QR::Encoder.new(version:, correction: :medium, margin: 4)`: `version` is the size, 1 to 10, of `17 + 4 * version` dots a
  side. `correction` is how much may be wrong for a reader to make up for it: `:low` 7%, `:medium` 15%, `:quartile` 25% or
  `:high` 30%. `margin` is of white dots around, and readers want 4.
- `encode(bytes)` returns the dots row by row, one byte for each, 1 for black. More than `capacity` bytes raise
  `ArgumentError`.
- `side` is the dots of a side with the margin, and `capacity` the most bytes that fit: 42 for version 3 and `:medium`, 271
  for the largest.

- `QR::Decoder.new(margin: 4)`: `margin` is of the white dots around, 0 if there are none.
- `decode(dots)` returns the bytes, or `nil` if the dots are no code of the versions 1 to 10, if more of them are wrong than
  `correction` makes up for, or if the code holds other than bytes, such as digits that are coded as digits.

Everything is coded as bytes. Digits and capital letters could take less room, but do not here. Text in UTF-8 is read as
such by the readers of phones, though the standard leaves that open.

It is the coding of ISO/IEC 18004, model 2. The codes are the same as those of qrencode 4.1.1, except that where two masks
suit a code equally well the two may choose different ones.

"QR Code" is a registered trademark of DENSO WAVE INCORPORATED.

## License

MIT
