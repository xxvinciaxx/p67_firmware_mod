#!/bin/sh
# Run after preparing and building the .048 module in a pinned Canopus checkout.
set -eu
upstream=$(cd "${1:?Pass the prepared Canopus checkout}" && pwd)
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"${HOST_CC:-cc}" -std=c11 -Wall -Werror -DCANOPUS_HOST \
  -I"$upstream/sdk/c" -I"$upstream/modules/ridehr/build/i18n" tests/ridehr_host.c "$upstream/runtime/ui/canopus_ui.c" -o "$tmp/host"
"$tmp/host"
lua tests/watchface.lua
python3 -m unittest discover -s tests -v
