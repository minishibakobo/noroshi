# picoruby-fsk

FSK modem for PicoRuby (mruby VM): bits to sound and back. A 1 is a tone of 1200 Hz and a 0 one of 2200 Hz.

It depends on no other gem, and uses Integers only.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-fsk'
```

## Usage

```ruby
modulator = FSK::Modulator.new(sample_rate: 8000, baud: 100)
pcm = modulator.modulate(bits)

demodulator = FSK::Demodulator.new(sample_rate: 8000, baud: 100)
bits = demodulator.demodulate(pcm)
demodulator.carrier?
```

- `FSK::Modulator.new(sample_rate:, baud:, mark: 1200, space: 2200, amplitude: 12000)`: `mark` is the tone of a 1 and
  `space` that of a 0.
- `modulate(bits)` returns the sound of all the bits.
- `FSK::Demodulator.new(sample_rate:, baud:, mark: 1200, space: 2200, squelch: 35)`: a sound in which the two tones
  have less than `squelch` percent of the loudness is no signal, and gives no bits. A pure tone has about 78. In loud noise
  try 20: more bits get through, some of them wrong.
- `demodulate(pcm)` takes the next sound, cut anywhere, and returns the bits read from it.
- `carrier?` is whether the other side is sending.

A String of bits has one byte for each bit, 0 or 1. A String of PCM has signed 16-bit little-endian samples of one
channel, as [picoruby-i2s](https://github.com/minishibakobo/picoruby-i2s) takes them. The bits read include a few before
the first one sent and after the last, so a frame has to mark its ends.

`sample_rate` is up to 192000, and a bit has 8 to 2048 samples: 8000 Hz carries up to 1000 bps and 1200 bps needs 9600 Hz
or more. Other settings raise `ArgumentError`.

## Tones that are hard to hear

Tones such as 18000 and 18500 Hz at a sample rate of 48000 work, but everything below them has to be filtered out on both sides.
The gem does not do that; `web/audio.js` of this repository shows how a page can.

- **To the speaker:** the sine has 64 steps, which adds weak tones at other frequencies. At 18500 Hz one of them is at 2500 Hz
  and can be heard.
- **From the microphone:** `squelch` compares the tones with the whole sound. Voices alone would silence the receiver.

## License

MIT
