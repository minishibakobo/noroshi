# picoruby-ook

On-off keying for PicoRuby (mruby VM): bits to light and back. A 1 is light and a 0 darkness.

It depends on no other gem, and uses Integers only. It drives no pin: it converts between bits and the times for which a
light is on and off.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-ook'
```

## Usage

```ruby
modulator = OOK::Modulator.new(baud: 100)
blinks = modulator.modulate(bits)

demodulator = OOK::Demodulator.new(baud: 100)
bits = demodulator.demodulate(blinks)
```

- `OOK::Modulator.new(baud:)` sends `baud` bits a second, 1 to 100000.
- `modulate(bits)` returns the light of all the bits, with equal bits in a row as one time.
- `OOK::Demodulator.new(baud:, max_run: 2100)`: a level that stays for more than `max_run` bits is no signal, and gives
  no more bits until it changes.
- `demodulate(blinks)` takes the next light, cut anywhere, and returns the bits read from it. A bit is read when half of
  it has passed, so the last one needs no change after it.

A String of bits has one byte for each bit, 0 or 1. A String of blinks has times in microseconds as signed 32-bit
little-endian integers: on is positive and off negative. A time is up to 1000000000, and times of one level in a row add
up. A program that watches a light can so report the time that has passed before the level changes.

Each change of level sets the clock anew, and a time may be up to half a bit off. A level that lasts less than half a
bit is no change. Many equal bits in a row need clocks that agree: 8 of them allow a difference of 6%, and 100 of them
0.5%. The darkness before a signal gives 0s, so a frame has to mark its ends.

## License

MIT
