// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import PackageDescription

// Tools/apply.sh keeps its Vorssaint checkout in work/, which is not part of this package.
let checkout = FileManager.default.fileExists(atPath: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("work").path) ? ["work"] : []

// The half of karaoke that listens, scores and decides is plain Foundation, so
// it builds and is tested here on its own, on Linux as well as macOS. The app
// compiles the very same files once the overlay is applied to Vorssaint.
let package = Package(
    name: "KaraokeEngine",
    targets: [
        .target(
            name: "KaraokeEngine",
            path: ".",
            exclude: [
                "Engine/Tests", "overlay/Tests", "overlay/Sources/Vorssaint/UI", "patches", "Tools", "README.md", "LICENSE",
                "UPSTREAM",
                // These need the app around them.
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeRecorder.swift",
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeService.swift",
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeWords.swift",
            ] + checkout,
            sources: [
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeSignal.swift",
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeScoring.swift",
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeGame.swift",
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeShow.swift",
                "overlay/Sources/Vorssaint/Services/Notch/NotchKaraokeSupport.swift",
                "overlay/Sources/Vorssaint/Core/NotchKaraokeStrings.swift",
                "Engine/Shims.swift",
            ]
        ),
        .testTarget(name: "KaraokeEngineTests", dependencies: ["KaraokeEngine"], path: "Engine/Tests"),
    ]
)
