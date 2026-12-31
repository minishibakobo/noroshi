# picoruby-sound_sim

The way of a sound from a speaker to a microphone, for tests without them. For PicoRuby (mruby VM).

It depends on no other gem, and no other gem needs it: only tests use it. The same seed gives the same sound.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-sound_sim'
```

## Usage

```ruby
path = SoundSim::Path.new(sample_rate: 8000, noise: 3000, echo: 30, echo_us: 20_000)
arrived = path.pass(pcm)
```

`pass(pcm)` takes a whole sound and returns it as it arrives. A String of PCM has signed 16-bit little-endian samples of
one channel. These happen in this order, and without a setting nothing does:

| Setting | Does |
|---|---|
| `ppm: 0` | the clock of the sender is this many millionths fast |
| `gain: 100` | percent of the strength |
| `clip: 32767` | the largest sample the speaker gives |
| `lowpass: 0` | the frequency in Hz from which higher tones get weaker, 6 dB an octave |
| `echo: 0, echo_us: 50000` | percent of the strength that comes again after that many microseconds |
| `gap_ms: 0, gap_every_ms: 1000` | silences of that length, at random and on average that often |
| `noise: 0` | the RMS of white noise |
| `seed: 1` | the random numbers |

The delay of an echo decides what it does: it strengthens a tone of which it is a whole number of periods, and cancels
one of which it is half a period more.

## License

MIT
