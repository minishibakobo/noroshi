#!/bin/bash
# usage: mkimage.sh BUILD_DIR OUT  (bootloader, partition table, app, storage -> one 4 MB image)
. ${W:-$HOME/work-qemu}/env.sh
cd $1 && esptool --chip esp32s3 merge-bin --pad-to-size 4MB -o $2 @flash_args
