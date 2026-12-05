// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// The few names karaoke borrows from the app, cut down to what it reads of
// them, so that its engine and its decisions also build and are tested on
// their own. The app has the real ones, and this file is never copied into it.

enum AppLanguage: String, CaseIterable {
    case enUS = "en-US"
    case ptBR = "pt-BR"
    case tr, ru, es, sk, de, fr, it, ja, ko, uk
    case zhHans = "zh-Hans"
    case zhTW = "zh-TW"
    case zhHK = "zh-HK"
}

enum FeatureStrings {}

enum DefaultsKey {
    static func featureAvailable(_ id: String) -> String { "featureAvailable.\(id)" }
    static let notchEnabled = "notchEnabled"
    static let notchHiddenModules = "notchHiddenModules"
    static let notchKaraokeEnabled = "notchKaraokeEnabled"
    static let notchKaraokeAuto = "notchKaraokeAuto"
}

enum AppFeature: String {
    case notch, notchKaraoke
    var availabilityKey: String { DefaultsKey.featureAvailable(rawValue) }
    func isAvailable(in defaults: UserDefaults) -> Bool { defaults.bool(forKey: availabilityKey) }
}

enum NotchModule: String, CaseIterable {
    case controls, music
}

enum NotchSupport {
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        AppFeature.notch.isAvailable(in: defaults) && defaults.bool(forKey: DefaultsKey.notchEnabled)
    }

    static func modules(in defaults: UserDefaults = .standard) -> [NotchModule] {
        let hidden = Set((defaults.string(forKey: DefaultsKey.notchHiddenModules) ?? "").split(separator: ",").map(String.init))
        return NotchModule.allCases.filter { !hidden.contains($0.rawValue) }
    }
}

struct RadialNowPlayingSnapshot: Equatable {
    let title: String?
    let artist: String?
    let appPID: Int32?
}

struct NotchPlayback: Equatable {
    let track: RadialNowPlayingSnapshot
    let isPlaying: Bool
    let elapsed: TimeInterval
    let duration: TimeInterval
    let rate: Double
    let sampledAt: Date
    var hasPosition: Bool = true
}

struct NotchLyricLine: Equatable {
    let time: Double
    let text: String
}

struct NotchLyrics: Equatable {
    let lines: [NotchLyricLine]
    let plain: String
    let instrumental: Bool

    func activeIndex(at position: Double, offset: Double = 0) -> Int? {
        guard position.isFinite, offset.isFinite else { return nil }
        let time = position - offset
        return lines.lastIndex { $0.time <= time }
    }
}
