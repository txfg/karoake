#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later

# Puts karaoke into a Vorssaint checkout: the new files from overlay/ and the
# edits to existing ones from patches/. With no argument it clones the pinned
# upstream commit into work/vorssaint-utils first. Safe to run again.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
{ read -r repository; read -r commit; } < "$root/UPSTREAM"
target="${1:-$root/work/vorssaint-utils}"
patch="$root/patches/vorssaint.patch"

if [ ! -d "$target/.git" ]; then
    git clone "${VORSSAINT_REPOSITORY:-$repository}" "$target"
    git -C "$target" checkout --quiet --detach "$commit"
fi

if [ "$(git -C "$target" rev-parse HEAD)" != "$commit" ]; then
    echo "note: $target is not at the pinned commit ${commit:0:7}, so the patch may need merging by hand" >&2
fi

if git -C "$target" apply --reverse --check "$patch" 2>/dev/null; then
    echo "The patch is already applied."
elif git -C "$target" apply --check "$patch" 2>/dev/null; then
    git -C "$target" apply "$patch"
elif [ $# -eq 0 ] && git -C "$target" checkout --quiet . && git -C "$target" apply --check "$patch" 2>/dev/null; then
    # The clone this script made, holding an earlier version of the patch.
    git -C "$target" apply "$patch"
    echo "Replaced an earlier version of the patch."
else
    echo "error: patches/vorssaint.patch does not apply to $target." >&2
    echo "Check out commit $commit there, or merge with: git -C \"$target\" apply --3way \"$patch\"" >&2
    exit 1
fi

cp -R "$root/overlay/." "$target/"
echo "Karaoke is in $target. Build it there with ./build.sh --dev"
