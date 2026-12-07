#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Draws moments of the show a take ends with, with the code the app draws
# them with, into a folder of pictures. Needs a Mac; Vorssaint itself is
# not needed, as what draws the show knows nothing of the rest of the app.
#
#   Tools/preview/render.sh [folder] [frames]
set -euo pipefail
cd "$(dirname "$0")/../.."
folder="${1:-build/preview}"
sources=overlay/Sources/Vorssaint
mkdir -p build
xcrun swiftc -O -swift-version 5 -parse-as-library -o build/karaoke-preview \
    "$sources/Services/Notch/NotchKaraokeSignal.swift" \
    "$sources/Services/Notch/NotchKaraokeScoring.swift" \
    "$sources/Services/Notch/NotchKaraokeGame.swift" \
    "$sources/Services/Notch/NotchKaraokeShow.swift" \
    "$sources/Services/Notch/NotchKaraokeSupport.swift" \
    "$sources/Core/NotchKaraokeStrings.swift" \
    Engine/Shims.swift \
    "$sources/UI/Notch/NotchKaraokeShowView.swift" \
    Tools/preview/Preview.swift
build/karaoke-preview "$folder" "${2:-}"
echo "The show is in $folder."
