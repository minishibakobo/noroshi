# picoruby-t4

The coding of a fax for PicoRuby (mruby VM): rows of black and white dots to bits and back, as ITU-T T.4 has it in one
dimension (Group 3, "modified Huffman").

It depends on no other gem. It is not a fax: calling, agreeing on a speed and the signals of T.30 are not in it.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-t4'
```

## Usage

```ruby
encoder = T4::Encoder.new(width: 37)
bits = encoder.encode(dots)     # any number of whole rows, and again for the next ones
bits << encoder.finish

decoder = T4::Decoder.new(width: 37)
rows = decoder.decode(bits)     # piece by piece
decoder.finished?               # => true
decoder.damaged                 # => 0
```

- `T4::Encoder.new(width:)` and `T4::Decoder.new(width:)`: the dots of a row, 1 to 2560. A fax has 1728. Both sides have to
  agree.
- `encode(dots)` takes one byte for each dot, 1 for black, and returns bits, one byte for each.
- `decode(bits)` takes the next bits, cut anywhere, and returns an Array of the rows that ended in them.
- `damaged` is how many rows arrived wrong. Each was returned as a copy of the last good one, or white if there was none.
- `finished?` is whether the page ended.

Each row begins with a mark that no row contains, so damage ends with its row. **A row has no number**: if its mark is lost
it is missing, and what follows moves up. A change that leaves the width of a row as it was goes unnoticed. Send each row
more than once where that matters.

The decoder keeps 20 bytes and two rows. fax2tiff of libtiff 4.5.1 reads what the encoder writes, and the decoder what it
writes.

## License

MIT
