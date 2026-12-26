#!/bin/sh
# Stage a clean pinned checkout with tools/prepare_p67.py --native-060 first.
set -eu
upstream=$(cd "${1:?Pass the prepared Canopus checkout}" && pwd)
cd "$(dirname "$0")/.."
target=xiaomi-band-10-pro-4.103.060
(
  cd "$upstream"
  target/debug/canopus target generate "$target" --targets-dir targets --check
)
diff -ru "canopus/ports/$target/generated" "$upstream/targets/$target/generated"
for suite in identity m1 watchface native mailbox relocations driver manager ridehr; do
  uv run --python 3.13 --with unicorn --with capstone --with pyelftools "tests/p67_$suite.py" "$upstream"
done
uv run --python 3.13 --with unicorn --with capstone tests/p67_core.py
