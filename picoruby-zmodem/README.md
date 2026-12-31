# picoruby-zmodem

ZMODEM for PicoRuby (mruby VM): files over any line that carries bytes both ways, with what gets lost sent again, and from
the middle on if the line broke.

It depends on no other gem. It has no line and no clock: a program gives it the bytes that came and the time, and takes
the bytes to send.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-zmodem'
```

## Usage

```ruby
# send. line is a UART, a socket or anything that gives "" if nothing has come
sender = Zmodem::Sender.new(name: "photo.jpg", size: File.size("photo.jpg"))
until sender.finished? || sender.failed?
  if sender.wanted
    file.seek(sender.wanted)
    sender.give(file.read(1024) || "")
  end
  line.write(sender.transmit)
  sender.receive(line.read || "", Machine.board_millis)
end
line.write(sender.transmit)

# receive
receiver = Zmodem::Receiver.new
until receiver.finished? || receiver.failed?
  receiver.receive(line.read || "", Machine.board_millis)
  receiver.accept if receiver.offered?
  file.write(receiver.data)
  line.write(receiver.transmit)
end
```

Both sides:

- `receive(bytes, now)` takes what came, or `""`, and the time in milliseconds.
- `transmit` returns what to send now, or `""`.
- `finished?` is whether all is said, `failed?` whether the other side gave up or is silent.
- `new(timeout: 10_000, tries: 10)`: how many milliseconds without an answer until the last question is asked again, and
  how often.

`Zmodem::Sender.new(name:, size:)` sends one file. `wanted` is the position from which it needs data, and `give(bytes)`
takes 1 to 1024 bytes from there. `skipped?` is whether the receiver did not want the file.

`Zmodem::Receiver.new` receives files one after the other. `offered?` is whether one waits to be decided on, with its
`name` and `size`; `accept(position = 0)` takes it, from the end of what is there already if the line broke, and `skip`
does not. `data` returns what has come since the last call, right and in order. `complete?` is whether the file came to
its end.

A file has less than 2**30 bytes.

## What it does not do

- A name comes from the other side. Directories are taken off it, but the program decides whether to overwrite a file.
- Commands of the other side are refused, not run.
- Of a file its name, size and data are sent, not its time or mode.
- A line that loses a piece of data whole, with its check value, makes the pieces after it count from the wrong place.
  ZMODEM has no numbers on them. The size will not fit in the end, and the rest is sent again, but the file is wrong. Losses
  that begin or end within a piece are noticed.

It has been tested in both directions with `sz` and `rz` of lrzsz.

## License

MIT
