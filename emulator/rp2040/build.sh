#!/bin/sh
# Builds a firmware for the RP2040: build.sh VARIANT GEMS NATIVE COMPILER
#   VARIANT   its name, GEMS as in hdlc,ook,morse, NATIVE 1 for compiled kernels, COMPILER 1 for eval
# PICORUBY_ROOT and PICO_SDK_PATH name the checkouts. All output goes to build/rp2040.
set -e
here=$(cd "$(dirname "$0")" && pwd)
export NOROSHI=$(cd "$here/../.." && pwd) MRUBY_CONFIG=$here/build_config.rb
out=$NOROSHI/build/rp2040
mkdir -p "$out"
export MRUBY_BUILD_DIR=$out/mruby-$1
(cd "$PICORUBY_ROOT" && VARIANT=$1 GEMS=$2 NOROSHI_NATIVE=$3 COMPILER=$4 rake -j4) > "$out/$1.rake.log" 2>&1
cmake -S "$here" -B "$out/$1" -DPICORUBY_ROOT="$PICORUBY_ROOT" -DMRUBY_BUILD="$MRUBY_BUILD_DIR" -DVARIANT="$1" -DCOMPILER="$4" > "$out/$1.cmake.log" 2>&1
make -C "$out/$1" -j4 > "$out/$1.make.log" 2>&1
arm-none-eabi-objcopy -O binary "$out/$1/fw.elf" "$out/$1/fw.bin"
echo "$1: flash $(stat -c %s "$out/$1/fw.bin") bytes, $(grep -E '^ +RAM:' "$out/$1.make.log" | tail -1 | tr -s ' ')"
