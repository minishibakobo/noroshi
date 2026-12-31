# picoruby-qr_image

Finds QR codes in a picture for PicoRuby (mruby VM): the brightness of each place of a picture to the dots of the codes
in it.

It depends on no other gem. It takes no picture, which a camera does, and it does not read what the dots say.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-qr_image'
```

## Usage

```ruby
finder = QRImage::Finder.new(width: 320, height: 240)
finder.find(picture).each { |dots| use(dots) }
```

- `QRImage::Finder.new(width:, height:)` takes the memory for pictures of this size, 21 to 4096 places a side. Keep it for
  all pictures.
- `find(picture)` takes a String of `width * height` bytes, row by row, 0 for black to 255 for white. It returns the dots of
  each code that it found, row by row, one byte for each, 1 for black, without a margin. The side is the square root of
  their number. A code may be there twice, and what looks like a code may be none: who reads the dots finds out.

A dot should be 3 places wide or more, and the code needs its white margin. A code of many dots suffers more from a camera
that looks at it from the side.

## quirc

The work is done by the half of [quirc](https://github.com/dlbeer/quirc) that finds codes, in C. `lib/quirc` has these files
of its commit `92ebeb5430247769c13c7836e6855fd75b75c850` as they are: `quirc.h`, `quirc_internal.h`, `quirc.c`, `identify.c`,
`version_db.c` and `LICENSE`. `decode.c`, the other half, is not there. `src/quirc.c` sets it to compute with `float`.

A Finder takes a byte for each place and about 20 KB. For quirc a picture has at most 254 shapes; a noisy or a full one has
more, and then nothing is found. A build with room for it can allow more, at 2 bytes more for each place and 16 for each
shape:

```ruby
conf.cc.defines << "QUIRC_MAX_REGIONS=10000"
```

`find` needs 2 to 3 KB of stack. The code is about 11 KB for an ESP32-S3.

## License

MIT, and ISC for `lib/quirc`: whoever passes a program with it on passes on `lib/quirc/LICENSE` too.
"QR Code" is a registered trademark of DENSO WAVE INCORPORATED.
