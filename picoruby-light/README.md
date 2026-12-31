# picoruby-light

Light for PicoRuby (mruby VM): shows the times for which a light is on and off with an LED, and reads them with a light
sensor on an ADC.

It depends on no other gem. The LED, the ADC and the clock are what the program gives it.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-light'
```

## Usage

```ruby
led = GPIO.new(5, GPIO::OUT)
Light::Writer.new(led, clock: Machine).write(blinks)

adc = ADC.new(8)
reader = Light::Reader.new(adc, clock: Machine, interval: 1000)
while true
  blinks = reader.read(50)
end
```

- `Light::Writer.new(led, clock:)`: `led` needs `write`, as a `GPIO` has, and `clock` needs `uptime_us`, as `Machine`
  has.
- `write(blinks)` shows the light, returns when it is over and leaves the LED off.
- `Light::Reader.new(adc, clock:, interval:, contrast: 100, memory: 1_000_000)`: `adc` needs `read_raw`, as an `ADC` has,
  and more light has to give a larger number. A reading is taken every `interval` microseconds.
- `read(count)` takes `count` readings, which lasts `count * interval` microseconds, and returns the light seen in them.

A String of blinks has times in microseconds as signed 32-bit little-endian integers: on is positive and off negative. A
time is up to 1000000000, and times of one level in a row add up.

There is no fixed line between on and off. The reader remembers the brightest and the darkest reading, and the line is in
the middle of them. The two approach each other by a factor of e in `memory` microseconds, so the reader follows the light
around, and light that stays on becomes darkness after a while. `memory` has to be longer than the longest light of a
message. While the two are less than `contrast` apart there is only darkness; `contrast` has to be more than the noise of
the readings from peak to peak.

Both methods wait by looking at the clock, and nothing is read between two calls of `read`: what the program does there
has to take less than half a bit.

## License

MIT
