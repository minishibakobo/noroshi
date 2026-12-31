# picoruby-picture_sim

What a camera sees of a picture, for tests. For PicoRuby (mruby VM).

It depends on no other gem, and no other gem needs it: only tests use it. The same seed gives the same noise.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-picture_sim'
```

## Usage

```ruby
camera = PictureSim::Camera.new(width: 320, height: 240, turn: 10, tilt: 20, blur: 1, noise: 8)
seen = camera.take(picture, width: 33)
```

- `PictureSim::Camera.new(width:, height:)` sees pictures of this size. What may be set besides:

| Setting | Meaning | Without it |
|---|---|---|
| `size` | how much of the shorter side the picture fills, in percent | 80 |
| `turn` | degrees, clockwise | 0 |
| `tilt` | how much shorter its far edge looks, in percent, up to 80 | 0 |
| `sideways` | the far edge is at the right, not at the top | `false` |
| `x`, `y` | how far it is from the middle, in places | 0 |
| `blur` | each place is an average with this many to each side | 0 |
| `black`, `white`, `around` | how bright black, white and what is around look | 30, 220, 128 |
| `shade` | how much darker the left edge is, in percent | 0 |
| `noise` | its standard deviation | 0 |
| `seed` | of the noise, 1 to 1000000000 | 1 |

- `take(picture, width:)` returns what it sees of a picture whose rows have `width` bytes.

A picture is a String with a byte for each place, row by row, 0 for black to 255 for white.

A real camera does more: it sharpens, it moves while it looks, a screen has dots of its own, and light shines back from it.

## License

MIT
