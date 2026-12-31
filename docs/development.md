# Development

How to build noroshi, test it and change it. The reasons behind the design are in [design.md](design.md) (Japanese).

## Quick start

This builds PicoRuby for your computer with all the gems. You need Linux, Ruby 3.3 or later, git, make, gcc and the headers
of OpenSSL (`apt-get install git make gcc libssl-dev`). If your distribution has an older Ruby, as Ubuntu 24.04 has, install one with
[rbenv](https://github.com/rbenv/rbenv) or a similar tool. Run it in the root of this repository:

```sh
export PICORUBY_ROOT=~/src/picoruby
git init -q $PICORUBY_ROOT && cd $PICORUBY_ROOT
git fetch -q --depth 1 https://github.com/picoruby/picoruby bfe79ff14051f0820415361abd3821a69392cfed && git checkout -q FETCH_HEAD
for s in mruby-bin-mrbc mruby-compiler picoruby-mruby/lib/mruby picoruby-mrubyc/lib/mrubyc picoruby-machine/lib/estalloc; do
  git submodule update --init --quiet --depth 1 mrbgems/$s
done
cd -

rake build:host                                  # build/host/host/bin/picoruby
rake poc                                         # two processes talk through imitated sound, light and radio
build/host/host/bin/picoruby your_program.rb
```

## Full setup

The `native` builds compile the computation of the gems to C with [Spinel](https://github.com/matz/spinel), and some tests
compare the gems with other programs. Do the quick start first. Tested on Ubuntu 24.04. Return to the root of this repository
afterwards.

```sh
apt-get install -y curl gcc-multilib golang-1.24-go minimodem direwolf lrzsz socat zbar-tools qrencode libtiff-tools
cd ~/src
pin() { git init -q "$2" && git -C "$2" fetch -q --depth 1 "https://github.com/$1" "$3" && git -C "$2" checkout -q FETCH_HEAD; }
pin minishibakobo/spinel-mrbgem spinel-mrbgem c5b55d6ee5a2e48f02e0fd56270b058248d6aadf
pin matz/spinel spinel "$(cat spinel-mrbgem/spinel.pin)"
(cd spinel && make deps && make -j4)             # 4 minutes on 4 cores
pin minishibakobo/picoruby-picotest-mutation picoruby-picotest-mutation b4374b0ecedf0c9ce94a40bba248e8efd3d4edcf
pin minishibakobo/picoruby-picotest-parallel picoruby-picotest-parallel e97d993c6eeddac7a331f94a6a1be81803bca3a1
git clone -q https://github.com/winebarrel/goish && git -C goish checkout -q 0581a4a734c4f45fe3d9b07a99786305a71e7772
(cd goish && PATH=/usr/lib/go-1.24/bin:$PATH go build -o bin/ish ./cmd/ish)

export PICORUBY_ROOT=~/src/picoruby SPINEL=~/src/spinel/bin/spinel SPINEL_MRBGEM_DIR=~/src/spinel-mrbgem
export PICOTEST_MUTATION_DIR=~/src/picoruby-picotest-mutation PICOTEST_PARALLEL_DIR=~/src/picoruby-picotest-parallel
export GOISH=~/src/goish/bin/ish
```

## Before you commit

```sh
rake build:host test:host build:host32 test:host32 build:native test:native build:native32 test:native32 test:others types
```

| Build | Is |
|---|---|
| `host` | PicoRuby with 64-bit Integers |
| `host32` | the Integers and gems of an M5Stack CoreS3; what fails here fails on the board |
| `native`, `native32` | the same two with the kernels compiled by Spinel; the tests also compare each kernel with its Ruby, byte by byte |

`rake test:NAME` alone does not build: it runs the binary of the last build.

- `test:others` compares the gems with Python, minimodem, Dire Wolf, lrzsz, goish, qrencode, zbar and libtiff.
- `types` checks every method against the signatures in `sig/` while the gems run.
- After a change to a gem, also run `rake "mutation[NAME]"`: it changes the gem's Ruby in one place at a time and checks that the
  tests notice. Add a test for each change that survives, or explain in `test/equivalent_mutants.txt` why none can notice.
- After a change to `web/` or to a gem that the page uses, run the tasks for the page below and commit `web/dist`.

## Other tasks

These need the `native` build unless noted. Results are in [results.md](results.md).

| Task | Measures |
|---|---|
| **Quality** | |
| `conditions` | messages that arrive as noise, echoes, flicker and so on get worse |
| `errors` | messages that arrive with wrong, missing or extra bits |
| `fec` | documents that arrive with each error correction, and why frames were lost |
| `resend` | time to resend a whole document or only what is missing |
| `collision` | messages that arrive when four stations share a channel |
| `meet:quality` | texts that arrive through a call as it gets narrower (needs the page) |
| `fax`, `pictures` | QR codes that are read after a bad line, or from a bad picture |
| `threads` | compiled kernels called from two threads at once |
| **Speed and size** | |
| `bench`, `bench:picture` | time for a second of sound, or for a picture (all four builds) |
| `meet:speed` | bytes a second that a call carries, by sound and by QR codes (needs the page and the `native` build) |
| `size` | what the compiled kernels add (all four builds) |
| **Load** | |
| `load` | memory while thousands of pictures are read (`host` and `native32`) |
| `meet:load` | memory while a call runs for `MINUTES` (needs the page) |
| **Demonstrations** (`host`) | |
| `poc`, `files`, `board` | processes that talk through imitated media, send files, or pass on posts |
| **Emulators** | |
| `rp2040` | two emulated RP2040 boards joined by wires; needs `PICO_SDK_PATH`, cmake, node and arm-none-eabi-gcc |
| [emulator/esp32s3](../emulator/esp32s3/README.md) | an emulated ESP32-S3; the setup takes about an hour |

`FLIP`, `DROP` and `EXTRA` (errors in 10000 bits) and `SEED` change `errors`, `poc` and the tests, as in
`FLIP=100 SEED=2 rake test:host`. The head of each script in `test/` and `poc/` lists its other settings.

## The demo page

The page needs [Emscripten](https://github.com/emscripten-core/emsdk) 7.0.0, the version that PicoRuby uses, and brotli. Its tests
need the `host` build, python3, zbar, Node.js and [Playwright](https://playwright.dev/) with its Chromium.

```sh
git clone -q --depth 1 --branch 7.0.0 https://github.com/emscripten-core/emsdk ~/emsdk
(cd ~/emsdk && ./emsdk install 7.0.0 && ./emsdk activate 7.0.0) && . ~/emsdk/emsdk_env.sh
apt-get install -y brotli

rake web:build     # build/web, web/dist: noroshi.html and noroshi_speed.html, each all in one file, and the extension
rake web:test      # in Chromium, with Playwright: layout on phones, sound and QR codes between two pages
rake web:webkit    # in WebKitGTK, which is close to Safari
rake web:serve     # http://localhost:8080
rake meet:test     # the extension and a shared tab, in a call between two pages of our own; needs xvfb
```

`web:webkit` is for Ubuntu 24.04 and needs `apt-get install -y dbus xvfb gir1.2-webkit2-4.1 python3-gi python3-gi-cairo gstreamer1.0-plugins-good
gstreamer1.0-plugins-bad gstreamer1.0-libav`.

## Where things are

| Directory | Holds |
|---|---|
| `picoruby-*` | the gems, each with its own tests, signatures and README |
| `lib`, `protocols` | a small DSL that names the settings both sides must share, and samples |
| `web` | the demo page, in `web/extension` what makes it an extension for Google Meet, and in `web/speed` a page that measures a call |
| `poc` | programs that connect the gems to imitated media |
| `spinel`, `build_config` | how the gems are built |
| `test`, `bench`, `emulator` | tests across gems, timing, emulated boards |

To add a gem, add its name to the lists in `build_config/gems.rb`, `test/types.rb` and `Rakefile`, and to `test/run.rb` and
`spinel/kernels.rb` if it has a kernel.

## Kernels

A kernel is the part of a gem that computes, in `mrblib/*_kernel.rb`. It is ordinary Ruby. In the `native` builds Spinel
compiles the same file to C and the classes call that instead, which is 10 times faster or more. All kernels are compiled in one set so that
they share Spinel's runtime. `KERNELS=fsk,hdlc` compiles only those two, and `KERNELS=fsk,hdlc+ish` makes two sets.

**Only one kernel of a set may run at a time.** Never call two from different cores, FreeRTOS tasks or interrupts. The Tasks of one
VM take turns and are safe.

Spinel and 32-bit boards set limits on the code of a kernel:

- Arguments and results are Integer, Float, true or false, or String. The types in `#:` comments must match `sig/`.
- Keep values within ±2³⁰.
- Spinel freezes string literals. Make a string to write to with `"\0" * n` or `String.new`.
- A function must not have a name that `Module` already uses, such as `name`.
- Passing the result of `getbyte` directly to another function can stop Spinel with an error about `sp_oint`.

## Pitfalls

- **32-bit builds** have no `pack`, `Integer#odd?`, `Math`, `flat_map`, and no `each_with_index` or `each_char` without a block.
  `picoruby-socket` does not build there, so it is only in `build_config/host.rb`.
- **Tasks:** a block that C calls, such as that of `Array.new`, cannot give way to another Task. `Task#value` does not wait: call
  `join` first.
- **CoreS3** needs its PSRAM and a stack of 32 KB; see [cores3.md](cores3.md).
- **quirc** gives up on a picture with more than 254 shapes. The builds for computers and browsers raise `QUIRC_MAX_REGIONS`.
  Do not edit `picoruby-qr_image/lib/quirc`; its settings are in `src/quirc.c`.
- **In the browser**, a Ruby loop must `sleep` on every turn, or the page freezes. In Safari `video.currentTime` always moves, so it
  does not tell that a new picture has come. Pass binary data through files in memory: strings are converted to UTF-8.
- **Tests of a call:** Playwright mutes Chromium, and the flag that answers questions for a camera breaks the capture of a tab.
  `test/meet.js` does without both.
- **Microphones:** echo cancellation, noise suppression and automatic gain remove the tones. Turn them off.
- **Tones near 18 kHz** need a filter; see the [README of fsk](../picoruby-fsk/README.md).

Comments, the READMEs of the gems and commit messages are in English.
