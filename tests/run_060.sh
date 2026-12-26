#!/bin/sh
# Stage a clean pinned checkout with tools/prepare_p67.py --native-060 first.
set -eu
upstream=$(cd "${1:?Pass the prepared Canopus checkout}" && pwd)
cd "$(dirname "$0")/.."
target=xiaomi-band-10-pro-4.103.060
(
  cd "$upstream"
  target/debug/canopus target generate "$target" --targets-dir targets --check
  # build_prod_all.sh uses the active list. Staging must not publish .060.
  listed=$(target/debug/canopus target list --names)
  active=$(target/debug/canopus target list --active --names)
  printf '%s\n' "$listed" | grep -Fxq "$target"
  printf '%s\n' "$active" | grep -Fxq xiaomi-band-10-pro-3.101.043
  if printf '%s\n' "$active" | grep -Fxq "$target"; then
    echo "Unexpected .060 target in production installer list" >&2
    exit 1
  fi
  echo ".060 Supervisor profile is staged and excluded from production watchfaces"
)
diff -ru "canopus/ports/$target/generated" "$upstream/targets/$target/generated"
for suite in identity m1 watchface native mailbox relocations driver manager ridehr; do
  uv run --python 3.13 --with unicorn --with capstone --with pyelftools "tests/p67_$suite.py" "$upstream"
done
uv run --python 3.13 --with unicorn --with capstone tests/p67_core.py
