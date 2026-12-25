#!/bin/sh
args=""
for a in "$@"; do
  case "$a" in
    --target=*) continue ;;
    -Os) a="-O1" ;;
    -ffunction-sections) continue ;;
  esac
  args="$args '$a'"
done
eval "exec arm-none-eabi-gcc $args -fno-aggressive-loop-optimizations"
