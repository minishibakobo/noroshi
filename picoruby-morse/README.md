# picoruby-morse

Morse code for PicoRuby (mruby VM): text to light and back.

It depends on no other gem, and uses Integers only. It drives no pin: it converts between text and the times for which a
light, or anything else that is on and off, is on and off.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-morse'
```

## Usage

```ruby
encoder = Morse::Encoder.new(wpm: 10)
blinks = encoder.encode("SOS")

decoder = Morse::Decoder.new(wpm: 10)
decoder.decode(blinks)   # => "SOS"
```

- `Morse::Encoder.new(wpm:)` sends `wpm` words a minute, 1 to 100. A word is 50 dots long, so a dot takes 1200 / `wpm`
  milliseconds.
- `encode(text)` returns the light of the text and the darkness of a space after it. It raises `ArgumentError` for a
  character that has no code.
- `Morse::Decoder.new(wpm:)` reads a sender of about 0.7 to 1.3 times `wpm`.
- `decode(blinks)` takes the next light, cut anywhere, and returns the text that ended in it. A space comes with the
  character after it.

The characters are those of ITU-R M.1677-1 in ASCII: the letters, the digits and `. , : ? ' - / ( ) " = + @`. Small
letters are sent as capitals. Spaces in a row are one, and those around a text are none. What is read but is no
character, such as light that stays on, is `*`, which has no code of its own.

A String of blinks has times in microseconds as signed 32-bit little-endian integers: on is positive and off negative. A
time is up to 1000000000, and times of one level in a row add up.

A dash is 3 dots long, and the darkness is 1 dot within a character, 3 after it and 7 for a space. The decoder draws the
lines at 2 and 5 dots, and a level that lasts less than half a dot is no change.

## License

MIT
