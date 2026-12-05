// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// The line being sung and the one after it, hung under the closed island in
/// a window of their own, and a finished take's score there for a moment.
/// Clicks pass straight through it, it takes no focus, and it steps aside
/// whenever the island opens, hides or shows something of its own.
final class NotchKaraokeStage {
    static let shared = NotchKaraokeStage()
    /// Room for two lines of words. The window is clear around them.
    private static let size = CGSize(width: 560, height: 84)
    /// The island's edge and the words keep this much apart.
    private static let gap: CGFloat = 6

    private var panel: OverlayPanel?
    private var islandWatch: AnyCancellable?
    private var placing = false
    private var settle: DispatchWorkItem?
    private var leave: DispatchWorkItem?
    /// How long a score stays once it is seen, and when it goes regardless.
    private var stay: TimeInterval?
    private var deadline = 0.0

    private init() {}

    /// The window as captures know it, which treat it as part of the island.
    var windowID: CGWindowID? {
        guard let panel, panel.isVisible, panel.windowNumber > 0 else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    /// Shows until hidden, for a take that is running.
    func show() {
        leave?.cancel()
        leave = nil
        stay = nil
        guard islandWatch == nil else { place(); return }
        // The island says when it moves, opens or hides, before it has. The
        // words follow on the next turn of the main queue, and once more
        // when its animation has come to rest.
        islandWatch = NotchService.shared.objectWillChange.sink { [weak self] in self?.placeSoon() }
        place()
    }

    /// Shows for a while, for a score. The while starts over when the island
    /// has had something of its own to say first, the next song's name as a
    /// rule, though never by much.
    func show(for seconds: TimeInterval) {
        show()
        stay = seconds
        deadline = ProcessInfo.processInfo.systemUptime + seconds + NotchKaraokeSupport.scoreGrace
        leave(after: seconds)
    }

    private func leave(after seconds: TimeInterval) {
        leave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        leave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, seconds), execute: work)
    }

    func hide() {
        leave?.cancel()
        leave = nil
        stay = nil
        settle?.cancel()
        settle = nil
        islandWatch = nil
        if panel?.isVisible == true { panel?.orderOut(nil) }
        // The window goes with its words. A take a week away makes another.
        panel = nil
    }

    private func placeSoon() {
        if !placing {
            placing = true
            DispatchQueue.main.async { [weak self] in
                self?.placing = false
                self?.place()
            }
        }
        // One look after the last change, however many came in a row.
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.place() }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    private func place() {
        guard islandWatch != nil else { return }
        guard let island = NotchService.shared.closedIslandFrame() else {
            if panel?.isVisible == true { panel?.orderOut(nil) }
            return
        }
        // A score with next to none of its stay left does not come back for it.
        if let stay = self.stay, panel?.isVisible != true, deadline - ProcessInfo.processInfo.systemUptime < min(1, stay) {
            hide()
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        // No wider than the display the island is on.
        let screen = NSScreen.screens.first { $0.frame.intersects(island) }?.frame
        let width = min(Self.size.width, screen?.width ?? Self.size.width)
        let frame = CGRect(x: (island.midX - width / 2).rounded(),
                           y: (island.minY - Self.gap - Self.size.height).rounded(),
                           width: width, height: Self.size.height)
        let sharing: NSWindow.SharingType = NotchSupport.showsInCaptures() ? .readOnly : .none
        if panel.sharingType != sharing { panel.sharingType = sharing }
        let moved = panel.frame != frame
        if moved { panel.setFrame(frame, display: false) }
        // Under the island, so whatever the island grows covers the words.
        let returning = !panel.isVisible
        if moved || returning { NotchService.shared.orderBelowIsland(panel) }
        if returning, let stay { leave(after: min(stay, deadline - ProcessInfo.processInfo.systemUptime)) }
    }

    private func makePanel() -> OverlayPanel {
        let panel = OverlayPanel(contentRect: CGRect(origin: .zero, size: Self.size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = NotchPanel.normalLevel
        panel.collectionBehavior = NotchPanel.overlayCollectionBehavior
        let host = NSHostingView(rootView: NotchKaraokeStageView())
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}

/// What the stage shows: the song's words while a take runs, then its score.
private struct NotchKaraokeStageView: View {
    @ObservedObject private var karaoke = NotchKaraokeService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        Group {
            if karaoke.phase == .finished, let result = karaoke.result {
                let text = FeatureStrings.notchKaraoke(l10n.language)
                // Without a score the one remark is why there is none.
                let remark = NotchKaraokeFeedback.bullets(for: result.report, strings: text, limit: 1).first
                if let score = result.report.score {
                    NotchKaraokeCaption(first: "\(text.score) \(score)", second: remark)
                } else {
                    NotchKaraokeCaption(first: remark ?? text.feedbackTooShort)
                }
            } else if karaoke.isSinging {
                NotchKaraokeVerses()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The page says the same to VoiceOver, once, when it is asked.
        .accessibilityHidden(true)
    }
}

/// The sung line over the next one, changing only where the lyrics do. Shows
/// nothing for a song without timed words, or with a video's borrowed ones
/// before they are lined up.
struct NotchKaraokeVerses: View {
    @ObservedObject private var music = NotchMusicService.shared
    @ObservedObject private var lyrics = NotchLyricsService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        if let playback = music.playback, playback.hasPosition, let words = lyrics.lyrics,
           !words.instrumental, !words.lines.isEmpty, lyrics.fitted {
            TimelineView(.explicit(words.changeDates(for: playback, offset: lyrics.offset, from: .now))) { context in
                let verses = NotchKaraokeSupport.verses(of: words, at: playback.position(at: context.date),
                                                        offset: lyrics.offset)
                NotchKaraokeCaption(first: verses.now ?? FeatureStrings.notchMusicExtras(l10n.language).waiting,
                                    second: verses.next, waiting: verses.now == nil)
            }
        }
    }
}

/// Two lines on the island's own black: the one that matters, and a quieter
/// one under it.
struct NotchKaraokeCaption: View {
    let first: String
    var second: String?
    /// The first line is a note about the song and not a line of it.
    var waiting = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 2) {
            Text(first)
                .font(.system(size: 15, weight: waiting ? .medium : .bold))
                .foregroundStyle(.white.opacity(waiting ? 0.55 : 1))
            if let second {
                Text(second)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .multilineTextAlignment(.center)
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: first)
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(.black, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
