// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

// The half of karaoke that listens, scores and decides is plain Foundation, so
// it builds and is tested here on its own, on Linux as well as macOS. The app
// compiles the very same files once the overlay is applied to Vorssaint.
let package = Package(
    name: "KaraokeEngine",
    targets: [
        .target(
            name: "KaraokeEngine",
            path: ".",
            exclude: ["Engine/Tests"],
            sources: [
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeSignal.swift",
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeScoring.swift",
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeSupport.swift",
                "overlay/Sources/Vorssaint/Core/NotchKaraokeStrings.swift",
                "Engine/Shims.swift",
            ]
        ),
        .testTarget(name: "KaraokeEngineTests", dependencies: ["KaraokeEngine"], path: "Engine/Tests"),
    ]
)
