#!/bin/bash
# Enforce external dependency lock (base OpenWrt + 4 feeds) without touching build-config's own commit.
# Usage: scripts/lock-feeds.sh [--verify-only]
set -euo pipefail

MODE="${1:-apply}"
WORKSPACE="${GITHUB_WORKSPACE:?GITHUB_WORKSPACE must point to openwrt-7dr7299 repo}"
LOCK_FILE="$WORKSPACE/locks/6.6.lock"
[ -f "$LOCK_FILE" ] || { echo "ERROR: missing lock file $LOCK_FILE" >&2; exit 1; }
# shellcheck source=/dev/null
source "$LOCK_FILE"

actual_base="$(git rev-parse HEAD)"
if [ "$actual_base" != "$BASE_OPENWRT_COMMIT" ]; then
  echo "ERROR: OpenWrt base HEAD=$actual_base != locked $BASE_OPENWRT_COMMIT" >&2
  exit 1
fi

if grep -qE '^src-git[[:space:]]+istore[[:space:]]' feeds.conf.default; then
  echo "ERROR: feeds.conf.default still references unused istore feed" >&2
  exit 1
fi

lock_one_feed() {
  local name="$1" expected="$2"
  local dir="feeds/$name"
  if [ "$MODE" = "--verify-only" ]; then
    [ -d "$dir/.git" ] || { echo "ERROR: missing feed repo $dir" >&2; exit 1; }
    local cur
    cur="$(git -C "$dir" rev-parse HEAD)"
    if [ "$cur" != "$expected" ]; then
      echo "ERROR: feed $name HEAD=$cur != locked $expected" >&2
      exit 1
    fi
    return 0
  fi

  if [ ! -d "$dir/.git" ]; then
    echo "ERROR: feed $dir not cloned yet; run './scripts/feeds update -a' first" >&2
    exit 1
  fi
  local cur
  cur="$(git -C "$dir" rev-parse HEAD)"
  if [ "$cur" != "$expected" ]; then
    git -C "$dir" fetch origin "$expected"
    git -C "$dir" checkout --detach "$expected"
  fi
  cur="$(git -C "$dir" rev-parse HEAD)"
  if [ "$cur" != "$expected" ]; then
    echo "ERROR: failed to lock feed $name to $expected (got $cur)" >&2
    exit 1
  fi
  echo "Locked feed $name -> $cur"
}

lock_one_feed packages  "$FEED_PACKAGES_COMMIT"
lock_one_feed luci      "$FEED_LUCI_COMMIT"
lock_one_feed routing   "$FEED_ROUTING_COMMIT"
lock_one_feed telephony "$FEED_TELEPHONY_COMMIT"

if [ "$MODE" != "--verify-only" ]; then
  # Rebuild feed indices against exact locked checkouts (no remote pull).
  ./scripts/feeds update -i
  ./scripts/feeds install -a
fi
