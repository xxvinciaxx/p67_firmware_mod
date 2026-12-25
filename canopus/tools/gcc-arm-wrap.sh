#!/bin/sh
# Rotate only the original arguments. Preserve spaces and shell metacharacters.
for arg in "$@"; do
  shift
  case "$arg" in
    --target=*|-ffunction-sections) continue ;;
    -Os) arg=-O1 ;;
  esac
  set -- "$@" "$arg"
done
exec arm-none-eabi-gcc "$@" -fno-aggressive-loop-optimizations
