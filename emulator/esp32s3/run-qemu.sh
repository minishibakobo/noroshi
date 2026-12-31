#!/bin/bash
# usage: run-qemu.sh BUILD_DIR FLASH_IMAGE LOG SECONDS [extra qemu args]
# Boots a flash image with the arguments of R2P2-ESP32's qemu_serve; UART goes to LOG.
# A line "free" is typed at the shell near the end.
. ${W:-$HOME/work-qemu}/env.sh
b=$1; img=$2; log=$3; secs=$4; shift 4
cp $b/qemu_efuse.bin $log.efuse
(sleep $((secs-20)); printf 'free\r'; sleep 20) | timeout $secs qemu-system-xtensa -M esp32s3 -m 8M \
  -drive file=$img,if=mtd,format=raw \
  -drive file=$log.efuse,if=none,format=raw,id=efuse \
  -global driver=nvram.esp32s3.efuse,property=drive,value=efuse \
  -global driver=timer.esp32s3.timg,property=wdt_disable,value=true \
  ${OCTAL--global driver=ssi_psram,property=is_octal,value=true} \
  -nic user,model=open_eth -display none -serial stdio -monitor none "$@" > $log 2>&1
rm -f $log.efuse
