#!/bin/bash
# usage: build-variant.sh base|ruby|native [app.rb]
# Rebuilds libmruby and the firmware for one variant in R2P2-ESP32/build-qemu and copies the results to out/.
set -e
W=${W:-$HOME/work-qemu}
. $W/env.sh
v=$1
unset NOROSHI_DIR NOROSHI_NATIVE KERNELS
if [ $v != base ]; then
  export NOROSHI_DIR=$W/noroshi SPINEL=$HOME/src/spinel/bin/spinel SPINEL_MRBGEM_DIR=$HOME/src/spinel-mrbgem
  export PICORUBY_ROOT=$W/R2P2-ESP32/components/picoruby-esp32/picoruby
fi
if [ $v = native ]; then export NOROSHI_NATIVE=1; fi
cd $W/R2P2-ESP32
B=${BUILD:-build-qemu}
rm -f storage/home/app.rb storage/home/app.mrb
if [ -n "$2" ]; then cp "$2" storage/home/; fi
rm -rf components/picoruby-esp32/picoruby/build/esp32-picoruby
cmake $B > $W/out/$v${SUF}-configure.log 2>&1
ninja -C $B -j2 > $W/out/$v${SUF}-build.log 2>&1
idf.py -B $B size > $W/out/$v${SUF}-size.txt 2>&1
mkdir -p $W/out/bins
cp $B/R2P2-ESP32.bin $W/out/bins/$v${SUF}.bin
$W/mkimage.sh $B $W/out/bins/$v${SUF}.flash.bin > /dev/null 2>&1
cp components/picoruby-esp32/picoruby/build/esp32-picoruby/lib/libmruby.a $W/out/bins/$v${SUF}.libmruby.a
cp $B/R2P2-ESP32.map $W/out/bins/$v${SUF}.map
cp $B/R2P2-ESP32.elf $W/out/bins/$v${SUF}.elf
