// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// What the stage holds at the moment, for its view.
final class NotchKaraokeStageModel: ObservableObject {
    /// The words of a take that is being sung, and its count.
    @Published fileprivate(set) var words = false
    /// A finished take's points, and when they came out.
    @Published fileprivate(set) var burst: NotchKaraokeBurst?
    @Published fileprivate(set) var began = Date.distantPast
    /// A take that was asked for has no score, and says why.
    @Published fileprivate(set) var remark = false
    /// The closed island's size, which everything here keeps clear of.
    @Published fileprivate(set) var island = CGSize.zero
    /// What was shown for a while is on its way out.
    @Published fileprivate(set) var fading = false
}

/// What karaoke shows around the closed island, in a window of its own: the
/// line being sung and the one after it with the take's count, hung under
/// the island, and a finished take's points, which come out of one side of it
/// with something going off around them. Clicks pass straight through it, it
/// takes no focus, and it steps aside whenever the island opens, hides or
/// shows something of its own.
final class NotchKaraokeStage {
    static let shared = NotchKaraokeStage()
    /// Room for two lines of words under the island and for what goes off
    /// beside it. The window is clear around them.
    private static let size = CGSize(width: 1160, height: 400)
    /// The island's edge and the words keep this much apart.
    static let gap = NotchKaraokeBurstFrame.gap

    private let model = NotchKaraokeStageModel()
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

    /// The words and the count of a take that is being sung, until told
    /// otherwise.
    func setWords(_ shown: Bool) {
        guard model.words != shown else { return }
        model.words = shown
        guard shown else {
            if stay == nil { hide() }
            return
        }
        // The last take's points make way for this one's words.
        if stay != nil {
            leave?.cancel()
            leave = nil
            stay = nil
            clear()
        }
        watch()
    }

    /// A finished take's points, for a while. The while starts over when the
    /// island has had something of its own to say first, the next song's
    /// name as a rule, though never by much.
    func celebrate(_ burst: NotchKaraokeBurst, for seconds: TimeInterval) {
        clear()
        model.burst = burst
        model.began = Date()
        hold(for: seconds)
    }

    /// Why the take just finished has no score, for a while.
    func remark(for seconds: TimeInterval) {
        clear()
        model.remark = true
        hold(for: seconds)
    }

    func hide() {
        leave?.cancel()
        leave = nil
        stay = nil
        settle?.cancel()
        settle = nil
        islandWatch = nil
        clear()
        if model.words { model.words = false }
        if panel?.isVisible == true { panel?.orderOut(nil) }
        // The window goes with what it showed. A take a week away makes another.
        panel = nil
    }

    private func hold(for seconds: TimeInterval) {
        stay = seconds
        deadline = ProcessInfo.processInfo.systemUptime + seconds + NotchKaraokeSupport.scoreGrace
        watch()
        // Unseen, it waits a little longer for the island to let it out.
        leave(after: panel?.isVisible == true ? seconds : seconds + NotchKaraokeSupport.scoreGrace)
    }

    private func leave(after seconds: TimeInterval) {
        leave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settleScore() }
        leave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, seconds), execute: work)
    }

    /// The score has had its while. The window stays for a take's words.
    private func settleScore() {
        leave?.cancel()
        leave = nil
        // Where it can be seen it fades first, and is gone a moment later.
        if !model.fading, model.burst != nil || model.remark, panel?.isVisible == true {
            model.fading = true
            leave(after: Self.fade)
            return
        }
        stay = nil
        clear()
        if !model.words { hide() }
    }

    private static let fade = 0.25

    private func clear() {
        if model.burst != nil { model.burst = nil }
        if model.remark { model.remark = false }
        if model.fading { model.fading = false }
    }

    private func watch() {
        guard islandWatch == nil else { place(); return }
        // The island says when it moves, opens or hides, before it has. The
        // stage follows on the next turn of the main queue, and once more
        // when its animation has come to rest.
        islandWatch = NotchService.shared.objectWillChange.sink { [weak self] in self?.placeSoon() }
        place()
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
            settleScore()
            guard islandWatch != nil else { return }
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        // No wider than the display the island is on, and hung from the
        // island's own top edge, with the island in the middle of it.
        let screen = NSScreen.screens.first { $0.frame.intersects(island) }?.frame
        let width = min(Self.size.width, screen?.width ?? Self.size.width)
        let frame = CGRect(x: (island.midX - width / 2).rounded(), y: (island.maxY - Self.size.height).rounded(),
                           width: width, height: Self.size.height)
        if model.island != island.size { model.island = island.size }
        let sharing: NSWindow.SharingType = NotchSupport.showsInCaptures() ? .readOnly : .none
        if panel.sharingType != sharing { panel.sharingType = sharing }
        let moved = panel.frame != frame
        if moved { panel.setFrame(frame, display: false) }
        // Under the island, so whatever the island grows covers the stage.
        // Windows are only ordered within a level, so it keeps the island's.
        let level = NotchService.shared.presentationWindow?.level ?? NotchPanel.normalLevel
        let levelled = panel.level != level
        if levelled { panel.level = level }
        let returning = !panel.isVisible
        if moved || returning || levelled { NotchService.shared.orderBelowIsland(panel) }
        guard returning, let stay else { return }
        // Points nobody saw come out do so again, now that they can be seen.
        if model.fading { model.fading = false }
        if model.burst != nil { model.began = Date() }
        leave(after: min(stay, deadline - ProcessInfo.processInfo.systemUptime))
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
        let host = NSHostingView(rootView: NotchKaraokeStageView(model: model))
        host.sizingOptions = []
        // The window lies over the camera housing, which is no reason to
        // move anything in it.
        host.safeAreaRegions = []
        panel.contentView = host
        return panel
    }
}

/// What the stage shows: the song's words and the take's count while it is
/// sung, and its points once it is over.
private struct NotchKaraokeStageView: View {
    @ObservedObject var model: NotchKaraokeStageModel
    @ObservedObject private var karaoke = NotchKaraokeService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let text = FeatureStrings.notchKaraoke(l10n.language)
        ZStack(alignment: .top) {
            VStack(spacing: 4) {
                if model.words {
                    NotchKaraokeVerses()
                    NotchKaraokeCount(meter: karaoke.meter, text: text, plated: true)
                } else if model.remark, let result = karaoke.result {
                    // Without a score the one remark is why there is none.
                    NotchKaraokeCaption(first: NotchKaraokeFeedback.bullets(for: result.report, strings: text, limit: 1).first
                        ?? text.feedbackTooShort)
                }
            }
            .padding(.top, model.island.height + NotchKaraokeStage.gap)
            if let burst = model.burst {
                NotchKaraokeBurstView(burst: burst, began: model.began, text: text, island: model.island)
                    .id(model.began)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(model.fading ? 0 : 1)
        .animation(reduceMotion || !model.fading ? nil : .easeOut(duration: 0.25), value: model.fading)
        // The page says the same to VoiceOver, once, when it is asked.
        .accessibilityHidden(true)
    }
}

/// A finished take's points coming out of the island with their show,
/// against the clock. The clock stops once nothing is moving.
private struct NotchKaraokeBurstView: View {
    let burst: NotchKaraokeBurst
    let began: Date
    let text: NotchKaraokeStrings
    let island: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var live = true

    var body: some View {
        let moving = live && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !moving)) { timeline in
            // At rest it is as it ends: all of its points, and nothing in the air.
            NotchKaraokeBurstFrame(burst: burst, score: text.score, best: text.newBest, island: island,
                                   age: moving ? max(0, timeline.date.timeIntervalSince(began)) : .infinity)
        }
        .onAppear {
            guard !reduceMotion else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + NotchKaraokeBurstFrame.lasting(burst.show)) { live = false }
        }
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
        // A long line is set a little smaller before it is cut short.
        .minimumScaleFactor(0.7)
        .truncationMode(.tail)
        .multilineTextAlignment(.center)
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: first)
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(.black, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
