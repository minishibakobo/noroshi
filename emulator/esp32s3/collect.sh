#!/bin/bash
# usage: collect.sh LOG  -- prints the program and shell output of a boot log without color codes
sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' $1 | tr -d '\r' | sed -n '/Available/,$p' | grep -v terminating
