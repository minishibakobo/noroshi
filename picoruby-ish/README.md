# picoruby-ish

ish for PicoRuby (mruby VM): any bytes as lines of text that can be pasted into a mail, and back, even if two of 62 lines
are lost or changed.

It depends on no other gem.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-ish'
```

## Usage

```ruby
text = Ish::Encoder.new(name: "photo.jpg").encode(data)

decoder = Ish::Decoder.new
data = decoder.decode(text)   # piece by piece
data << decoder.finish
decoder.complete?             # => true
decoder.name                  # => "photo.jpg"
```

- `Ish::Encoder.new(name:, form: :jis7, size: nil)`: a name of up to 200 bytes without directories and spaces. Longer ones than 8 and 3
  characters are in the comment on top only, and are cut to that without it.
- `encode(data)` returns the lines, 79 bytes for 60 of data, and 2 lines more for each 60. With the `size` of the file given
  before, it takes the data in pieces, and returns the lines of each block that is full, and the last ones with the last byte.
- `decode(text)` takes the next text, cut anywhere, and returns the data of the blocks that ended in it. Other lines, any
  ends of lines and blanks at the end do not matter. A decoder reads one file.
- `finish` says that no more text comes, and returns the data of a block without its end.
- `complete?` is whether the whole file was read and its check value is right. **Until then what was returned may be
  wrong.** `failed?` is whether it cannot be read any more.
- `name` and `size` are nil before the first line. Directories are taken off a name.

The decoder keeps one block, 5.9 KB, however long the file is. The encoder returns the whole text at once, or with `size`
keeps one block too.

## The format

The `form` is `:jis7`, of 7-bit characters, or `:jis8` or `:sjis`, which hold 66 and 70 bytes in a line in place of 60. Those
two use bytes over 127, as Shift_JIS has them: **a way that turns the text into UTF-8 breaks them.** Files in several volumes
and the time of a file are not supported. [goish](https://github.com/winebarrel/goish) reads and writes the same lines; other programs were not tried.

The computation is written after goish by winebarrel, which is in the public domain by
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

## License

MIT
