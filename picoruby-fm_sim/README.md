# picoruby-fm_sim

The way of a sound through an FM transmitter, the air and a receiver, for tests without them. For PicoRuby (mruby VM).

It depends on no other gem, and no other gem needs it: only tests use it. It drives no radio. The same seed gives the same
sound.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-fm_sim'
```

## Usage

```ruby
path = FMSim::Path.new(sample_rate: 24_000, cn: 12, offset: 500)
arrived = path.pass(pcm)
```

`pass(pcm)` takes a whole transmission and returns what comes out of the receiver. A String of PCM has signed 16-bit
little-endian samples of one channel. The sound moves the phase of a carrier, noise is added to it, a filter of 6 kHz to
either side lets it through, and the turning of what is left is the sound again, from 300 to 3000 Hz. As with real FM, a signal
that gets weaker stays clear for long and then is lost suddenly.

| Setting | Is |
|---|---|
| `sample_rate:` | 20000 to 48000 |
| `cn: 40` | how many dB the carrier is over the noise in the filter, 0 to 60 |
| `offset: 0` | how many Hz the receiver is beside the transmitter |
| `deviation: 3000` | how many Hz a tone of 2200 Hz with an amplitude of 12000 moves the carrier |
| `limit: 5000` | the most it is moved |
| `pre_emphasis: true`, `de_emphasis: true` | whether the transmitter makes high tones stronger and the receiver weaker, 750 microseconds |
| `cut_ms: 0` | for so long at the start nothing of the transmitter is heard |
| `around_ms: 100` | the noise without a carrier before and after |
| `seed: 1` | the random numbers |

## License

MIT
