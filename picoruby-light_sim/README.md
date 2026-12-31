# picoruby-light_sim

Stand-ins for a clock, an LED and a light sensor, for tests without them. For PicoRuby (mruby VM).

It depends on no other gem, and no other gem needs it: only tests use it. The same seed gives the same readings.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-light_sim'
```

## Usage

```ruby
clock = LightSim::Clock.new
led = LightSim::LED.new(clock: clock)
# a program that calls led.write(0 or 1) and clock.uptime_us
blinks = led.blinks

clock = LightSim::Clock.new
sensor = LightSim::Sensor.new(blinks, clock: clock, noise: 30, flicker: 200)
# a program that calls sensor.read_raw and clock.uptime_us
```

- `LightSim::Clock` has the `uptime_us` of `Machine`. No real time passes: each look moves it by `step: 20`
  microseconds. `ppm: 0` is how fast it is, and `stall: 0, stall_every: 100000` lets the program stand still for `stall`
  microseconds at random. `time` is the true time.
- `LightSim::LED` has the `write` of a `GPIO`. `blinks` is the light it has shown so far.
- `LightSim::Sensor` has the `read_raw` of an `ADC`, and sees the blinks from the time 0 of its clock on.

| Setting of `Sensor` | Does |
|---|---|
| `dark: 200`, `light: 1000` | the reading without the LED, and what the LED adds |
| `rise: 0`, `fall: 0` | the time constants of the sensor in microseconds |
| `flicker: 0`, `flicker_hz: 100` | a lamp that adds 0 to `flicker`, that often a second |
| `lamp: 0`, `lamp_at: 0` | a steady lamp, lit at that time in microseconds |
| `noise: 0` | the RMS of white noise |
| `full: 4095` | the largest reading |
| `seed: 1` | the random numbers |

A String of blinks has times in microseconds as signed 32-bit little-endian integers: on is positive and off negative.

## License

MIT
