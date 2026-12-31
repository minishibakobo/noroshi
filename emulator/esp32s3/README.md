# noroshi on an emulated ESP32-S3

[R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32) with the gems in Espressif's QEMU. Nothing here is the speed of a board.

`check.rb` calls the gems that carry data, except wav, light, sequence and qr_image, and prints sums of what comes out. Its lines `OUT` and `TEXT` are the same on Linux and in QEMU,
with the kernels in Ruby and compiled.

| Used | Version |
|---|---|
| R2P2-ESP32 | bdb575a, with picoruby at bfe79ff |
| ESP-IDF, and its compiler | v5.5.4, esp-14.2.0_20260121 |
| QEMU | esp_develop_9.2.2_20250817 |
| esp_littlefs | v1.20.4 |

## Steps

All goes to `$W`, `~/work-qemu` if it is not set. `r2p2.patch` adds the gems to the build of R2P2. `NOROSHI_NATIVE=1`
compiles the kernels.

```sh
export W=~/work-qemu NOROSHI=/path/to/noroshi; mkdir -p $W/out && cd $W
cp $NOROSHI/emulator/esp32s3/*.sh .; git clone -q $NOROSHI noroshi
apt-get install -y libslirp0
git clone -q --depth 1 --branch v5.5.4 --recursive --shallow-submodules https://github.com/espressif/esp-idf.git
export IDF_PATH=$PWD/esp-idf IDF_TOOLS_PATH=$PWD/idf-tools
python3 $IDF_PATH/tools/idf_tools.py install qemu-xtensa xtensa-esp-elf esp-rom-elfs
python3 $IDF_PATH/tools/idf_tools.py install-python-env

git clone -q https://github.com/picoruby/R2P2-ESP32 && git -C R2P2-ESP32 checkout -q bdb575a
(cd R2P2-ESP32 && git submodule update --init && cd components/picoruby-esp32/picoruby &&
 git fetch -q origin bfe79ff14051f0820415361abd3821a69392cfed && git checkout -q FETCH_HEAD && git submodule update --init --recursive &&
 CC=gcc AR=ar rake -m -j2)
# env.sh turns the component manager off, so its one component comes from its own repository
git clone -q --recursive -b v1.20.4 https://github.com/joltwallet/esp_littlefs.git R2P2-ESP32/components/joltwallet__littlefs
rm R2P2-ESP32/components/joltwallet__littlefs/idf_component.yml R2P2-ESP32/main/idf_component.yml
(cd R2P2-ESP32 && git apply $NOROSHI/emulator/esp32s3/r2p2.patch)

. ./env.sh && cd R2P2-ESP32
idf.py -B build-qemu-psram -D SDKCONFIG_DEFAULTS="sdkconfig.defaults;sdkconfigs/qemu;sdkconfigs/spiram_quad" \
  -D SDKCONFIG=build-qemu-psram/sdkconfig -D PICORB_VM=mruby set-target esp32s3 && cd ..
```

QEMU needs an image of the eFuses with `BLK_VERSION_MAJOR` 1, or it waits for the ADC for ever. `idf.py qemu efuse-burn` makes
the file; if it then fails, `espefuse` writes the value:

```sh
B=R2P2-ESP32/build-qemu-psram
(cd R2P2-ESP32 && idf.py -B build-qemu-psram qemu efuse-burn --do-not-confirm BLK_VERSION_MAJOR 1)
qemu-system-xtensa -M esp32s3 -m 8M -drive file=$B/qemu_efuse.bin,if=none,format=raw,id=efuse \
  -global driver=nvram.esp32s3.efuse,property=drive,value=efuse -global driver=timer.esp32s3.timg,property=wdt_disable,value=true \
  -global driver=esp32s3.gpio,property=strap_mode,value=0x07 -nographic -monitor none -serial tcp::5599,server,nowait &
espefuse --chip esp32s3 --port socket://localhost:5599 --before no-reset --do-not-confirm burn-efuse BLK_VERSION_MAJOR 1; kill %1
```

Then build one of `base`, `ruby` and `native`, run it for 170 seconds, and compare:

```sh
export BUILD=build-qemu-psram SUF=-now OCTAL="" PICORB_TASK_STACK_SIZE=32768
cp $NOROSHI/emulator/esp32s3/check.rb app.rb
./build-variant.sh native $PWD/app.rb
./run-qemu.sh R2P2-ESP32/build-qemu-psram out/bins/native-now.flash.bin out/native.log 170
./collect.sh out/native.log | grep "^OUT\|^TEXT" > board.txt
$NOROSHI/build/host/host/bin/picoruby app.rb | grep "^OUT\|^TEXT" | diff - board.txt && echo same
```

`-icount shift=3,align=off,sleep=off` after the seconds makes the clock go 8 ns for each instruction, so the lines `TIME` count
instructions: 125 for a microsecond.

The steps have not been run in one go from an empty directory.
