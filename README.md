# noroshi

Send text and data between devices without a network: as sound, as light, or as QR codes on a screen.

noroshi (狼煙, "smoke signal") is a set of small gems for [PicoRuby](https://github.com/picoruby/picoruby). Each gem does one
conversion and depends on no other gem, so you take only the ones you need and connect them yourself.

## Try it in a browser

**<https://minishibakobo.github.io/noroshi/>** runs these gems in PicoRuby compiled to WebAssembly. Its interface is in Japanese.

1. Open the page in Chrome.
2. Press **QR**, check **カメラを使わず、このページの中で読む** ("read inside this page, without a camera") and press the
   **送る** ("send") button below the text. A QR code appears.
3. The badge on **受ける** ("receive") changes to 1: the page has read its own code.

The page is one file, [`web/dist/noroshi.html`](web/dist/noroshi.html), and loads nothing else from the network. You can also
download it and open it from the disk.

To send between two devices, see [docs/browser.md](docs/browser.md); to send through a Google Meet call in Chrome, see
[docs/meet.md](docs/meet.md) (both Japanese).

## Use the gems

Add the gems you need to your PicoRuby build configuration. They are made for the mruby VM. Support for
mruby/c is in progress.

```ruby
conf.gem gemdir: "/path/to/noroshi/picoruby-hdlc"
conf.gem gemdir: "/path/to/noroshi/picoruby-fsk"
conf.gem gemdir: "/path/to/noroshi/picoruby-wav"
```

This program writes "hello" to a sound file and reads it back:

```ruby
# send: bytes -> bits -> sound
bits = HDLC::Encoder.new.encode("hello")
pcm = FSK::Modulator.new(sample_rate: 8000, baud: 100).modulate(bits)
File.open("hello.wav", "wb") do |file|
  wav = WAV::Writer.new(file, sample_rate: 8000)
  wav.write(pcm)
  wav.close
end

# receive: sound -> bits -> bytes, in pieces of any size
demodulator = FSK::Demodulator.new(sample_rate: 8000, baud: 100)
decoder = HDLC::Decoder.new
File.open("hello.wav", "rb") do |file|
  wav = WAV::Reader.new(file)
  while pcm = wav.read(512)
    decoder.decode(demodulator.demodulate(pcm)).each { |message| puts message }
  end
end
```

If you have no build of your own yet, [docs/development.md](docs/development.md) makes one with all the gems.

## The gems

A sender converts a whole message at once. A receiver takes its input in pieces of any size and keeps what is unfinished.
All data between gems is a `String`. Each README describes the settings and the format.

| Gem | Converts | Classes |
|---|---|---|
| [hdlc](picoruby-hdlc) | bytes ⇄ bits, in frames with a checksum | `HDLC::Encoder`, `Decoder` |
| [fsk](picoruby-fsk) | bits ⇄ sound, as two tones | `FSK::Modulator`, `Demodulator` |
| [wav](picoruby-wav) | sound ⇄ WAV file | `WAV::Writer`, `Reader` |
| [ook](picoruby-ook) | bits ⇄ light, on and off | `OOK::Modulator`, `Demodulator` |
| [morse](picoruby-morse) | text ⇄ light, in Morse code | `Morse::Encoder`, `Decoder` |
| [light](picoruby-light) | light ⇄ an LED and a light sensor | `Light::Writer`, `Reader` |
| [qr](picoruby-qr) | bytes ⇄ the dots of a QR code | `QR::Encoder`, `Decoder` |
| [qr_image](picoruby-qr_image) | camera picture → the dots of the QR codes in it | `QRImage::Finder` |
| [t4](picoruby-t4) | rows of dots ⇄ bits, as a fax codes them | `T4::Encoder`, `Decoder` |
| [nrzi](picoruby-nrzi) | bits ⇄ NRZI levels | `NRZI::Encoder`, `Decoder` |
| [ax25](picoruby-ax25) | bytes ⇄ AX.25 frames of amateur packet radio | `AX25::Encoder`, `Decoder` |
| [ish](picoruby-ish) | bytes ⇄ lines of text that survive the loss of some | `Ish::Encoder`, `Decoder` |
| [zmodem](picoruby-zmodem) | files ⇄ any two-way line, with resending | `Zmodem::Sender`, `Receiver` |
| [convolutional_code](picoruby-convolutional_code) | bits ⇄ twice as many, to correct flipped bits | `ConvolutionalCode::Encoder`, `Decoder` |
| [reed_solomon](picoruby-reed_solomon) | bytes ⇄ bytes with spare ones, to replace lost parts | `ReedSolomon::Encoder`, `Decoder` |
| [fragment](picoruby-fragment) | a long message ⇄ numbered pieces | `Fragment::Splitter`, `Joiner` |
| [sequence](picoruby-sequence) | repeated messages ⇄ each of them once | `Sequence::Encoder`, `Decoder` |

More gems imitate the real world for tests: [bit_sim](picoruby-bit_sim), [sound_sim](picoruby-sound_sim),
[light_sim](picoruby-light_sim), [fm_sim](picoruby-fm_sim) and [picture_sim](picoruby-picture_sim).

## What has been tested

noroshi is a prototype. Most of it has run only against simulations and in emulators.

| | On real devices | In simulation |
|---|---|---|
| Sound at 100 bps | two phones, up to about 30 cm apart: 10 of 10 messages | works with noise as loud as the signal |
| Sound at 300 bps | arrived once | works |
| Sound at 18 kHz, hard to hear | not tested | works |
| One QR code | read by a phone camera | works |
| QR codes shown in turn, by a phone camera | not tested | works |
| QR codes through Google Meet, by sharing a tab | both ways, within one Mac | works between two pages of our own |
| Sound, or the extension, through Google Meet | not tested | works between two pages of our own |
| Light and Morse code | not tested | works |
| Packet radio | not tested; no radio is controlled | exchanges sound files with Dire Wolf |
| ESP32-S3 and RP2040 | not tested | run in emulators |

Numbers and conditions are in [docs/results.md](docs/results.md) (Japanese).

## Documentation

| To | Read |
|---|---|
| use the demo between two devices | [docs/browser.md](docs/browser.md) (Japanese) |
| send through a Google Meet call | [docs/meet.md](docs/meet.md) (Japanese) |
| use a gem | the README in its directory |
| build, test and change the code | [docs/development.md](docs/development.md) |
| learn why it is built this way | [docs/design.md](docs/design.md) (Japanese) |
| see what was measured and what is unknown | [docs/results.md](docs/results.md) (Japanese) |
| run it on an M5Stack CoreS3 | [docs/cores3.md](docs/cores3.md) (Japanese) |
