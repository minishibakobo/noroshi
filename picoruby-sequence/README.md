# picoruby-sequence

Numbers for messages that are sent again and again, for PicoRuby (mruby VM): the receiver gets each message once, however
often it arrives, and knows which ones are missing.

It depends on no other gem. It asks for nothing to be sent again.

## Installation

Add this line to your PicoRuby build configuration, with the path of this directory:

```ruby
conf.gem gemdir: '/path/to/picoruby-sequence'
```

## Usage

```ruby
encoder = Sequence::Encoder.new(session: 4711)
sent = %w[one two three].map { |text| encoder.encode(text) }

decoder = Sequence::Decoder.new
(sent + sent).each { |bytes| text = decoder.decode(bytes) and puts text }
decoder.missing
```

- `Sequence::Encoder.new(session:)`: `session`, 0 to 65535, tells the messages of this sender from those of any other. The
  numbers begin at 0 with each encoder, so give each a new session, such as a random number.
- `encode(bytes)` returns `bytes` with 4 before them: the session and the number. The same bytes given twice are two
  messages. After 65536 of them it goes on with the next session.
- `Sequence::Decoder.new(window: 256)` remembers which of the last `window` numbers came, with a byte for each.
- `decode(bytes)` returns the message, or `nil` if it was there before. Those in between may come later. What is more than
  `window` behind the highest number counts as seen.
- `seen?(bytes)` is whether the message was there before. The first 4 bytes are enough. It does not count as receiving it.
- `number` is that of the last new message, and `missing` has those below the highest that did not come.

A message of another session makes the decoder forget the last one. If two senders take turns, use a decoder for each. There is no
check value, so pass only bytes that something else has checked, such as HDLC.

## License

MIT
