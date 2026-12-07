// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import SwiftUI

/// Draws moments of the show a take ends with into pictures, with the
/// very code the app draws them with, over a desktop made up for it: a
/// sheet of moments for each act alone and for a few whole shows, and,
/// asked for a film, two of them: the acts one after the other, and
/// the takes.
///
///     Tools/preview/render.sh [folder] [film]
@main
enum ShowPreview {
    static let stage = CGSize(width: 1160, height: 400)
    static let island = CGSize(width: 196, height: 34)

    struct Shot {
        let name: String
        let show: NotchKaraokeShow
        var light = false
        var best = false
    }

    @MainActor
    static func main() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let folder = URL(fileURLWithPath: arguments.first ?? "build/preview")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var scenes: [Shot] = []
        for act in NotchKaraokeShow.Act.allCases {
            scenes.append(Shot(name: "act-\(act)", show: NotchKaraokeShow(stars: 4, seed: 11, acts: [act])))
        }
        scenes.append(Shot(name: "take-1-star", show: NotchKaraokeShow(stars: 1, seed: 5)))
        scenes.append(Shot(name: "take-2-stars", show: NotchKaraokeShow(stars: 2, seed: 8)))
        scenes.append(Shot(name: "take-3-stars", show: NotchKaraokeShow(stars: 3, seed: 4)))
        scenes.append(Shot(name: "take-4-stars", show: NotchKaraokeShow(stars: 4, seed: 21)))
        scenes.append(Shot(name: "take-5-stars", show: NotchKaraokeShow(stars: 5, seed: 2), best: true))
        scenes.append(Shot(name: "take-5-stars-again", show: NotchKaraokeShow(stars: 5, seed: 17)))
        scenes.append(Shot(name: "take-5-stars-thrice", show: NotchKaraokeShow(stars: 5, seed: 31, acts: [.stars, .lights, .confetti])))
        scenes.append(Shot(name: "light-desk-rays-lights", show: NotchKaraokeShow(stars: 4, seed: 3, acts: [.rays, .lights]), light: true))
        scenes.append(Shot(name: "light-desk-stars-floor", show: NotchKaraokeShow(stars: 5, seed: 6, acts: [.stars, .floor, .confetti]),
                            light: true))

        for scene in scenes {
            let last = NotchKaraokeBurstFrame.lasting(scene.show)
            let moments = [0.42, 0.62, 0.9, 1.3, 1.8, min(2.6, last - 0.35)]
            let sheet = VStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 2) {
                        Desk(scene: scene, age: moments[row * 2])
                        Desk(scene: scene, age: moments[row * 2 + 1])
                    }
                }
            }
            try write(sheet, to: folder.appendingPathComponent(scene.name + ".png"), scale: 1)
            print("drew", scene.name, scene.show.acts.map { "\($0)" }.joined(separator: "+"))
        }

        guard arguments.dropFirst().first == "film" else { return }
        try film(scenes.filter { $0.name.hasPrefix("act-") }, to: folder.appendingPathComponent("acts.mp4"))
        try film(scenes.filter { !$0.name.hasPrefix("act-") }, to: folder.appendingPathComponent("takes.mp4"))
    }

    /// One after the other, each from its first moment to a little after its last.
    @MainActor
    static func film(_ scenes: [Shot], to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(stage.width), AVVideoHeightKey: Int(stage.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_400_000],
        ])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: Int(stage.width), kCVPixelBufferHeightKey as String: Int(stage.height),
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        var count: Int64 = 0
        for scene in scenes {
            let last = NotchKaraokeBurstFrame.lasting(scene.show) + 0.7
            for index in 0..<Int(last * 30) {
                let renderer = ImageRenderer(content: Desk(scene: scene, age: Double(index) / 30))
                renderer.scale = 1
                guard let image = renderer.cgImage, let pool = frames.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
                var made: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                guard let buffer = made else { throw CocoaError(.fileWriteUnknown) }
                CVPixelBufferLockBaseAddress(buffer, [])
                let canvas = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(stage.width), height: Int(stage.height),
                                       bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                       bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
                canvas?.draw(image, in: CGRect(origin: .zero, size: stage))
                CVPixelBufferUnlockBaseAddress(buffer, [])
                while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
                guard frames.append(buffer, withPresentationTime: CMTime(value: count, timescale: 30)) else {
                    throw writer.error ?? CocoaError(.fileWriteUnknown)
                }
                count += 1
            }
            print("filmed", scene.name)
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    @MainActor
    static func write<Content: View>(_ view: Content, to url: URL, scale: CGFloat) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        let picture = NSBitmapImageRep(cgImage: image)
        let data = url.pathExtension == "jpg" ? picture.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
            : picture.representation(using: .png, properties: [:])
        guard let data else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }
}

/// The top of a screen as the stage's window lies on it: a desktop, a
/// window on it, the menu bar, and the island over the stage.
struct Desk: View {
    let scene: ShowPreview.Shot
    let age: Double
    var label = true
    private static let lines: [CGFloat] = [220, 520, 470, 540, 300, 500, 530, 410, 480]

    var body: some View {
        let island = ShowPreview.island
        ZStack(alignment: .top) {
            LinearGradient(colors: scene.light ? [Color(red: 0.62, green: 0.78, blue: 0.95), Color(red: 0.93, green: 0.9, blue: 0.86)]
                : [Color(red: 0.07, green: 0.06, blue: 0.2), Color(red: 0.2, green: 0.08, blue: 0.24)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // A window, as there usually is one under the island.
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 11, height: 11) }
                    Spacer()
                }
                .padding(12)
                .background(scene.light ? Color(white: 0.9) : Color(white: 0.17))
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(0..<9, id: \.self) { line in
                        RoundedRectangle(cornerRadius: 3)
                            .fill((scene.light ? Color.black : Color.white).opacity(line == 0 ? 0.5 : 0.16))
                            .frame(width: Self.lines[line], height: line == 0 ? 14 : 9)
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(scene.light ? Color.white : Color(white: 0.11))
            }
            .frame(width: 640, height: 330)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .offset(x: -150, y: 86)
            // The menu bar.
            HStack(spacing: 18) {
                Image(systemName: "apple.logo")
                ForEach(["Music", "File", "Edit", "Song", "View", "Controls"], id: \.self) { Text($0).fontWeight($0 == "Music" ? .bold : .regular) }
                Spacer()
                Image(systemName: "wifi")
                Image(systemName: "battery.75")
                Text("Sat 21:14")
            }
            .font(.system(size: 13))
            .foregroundStyle(scene.light ? Color.black.opacity(0.85) : Color.white.opacity(0.9))
            .padding(.horizontal, 16)
            .frame(height: island.height)
            .background((scene.light ? Color.white : Color.black).opacity(0.28))
            NotchKaraokeBurstFrame(burst: NotchKaraokeBurst(points: 48_260, score: [38, 52, 68, 81, 94][scene.show.stars - 1],
                                                           newBest: scene.best, show: scene.show),
                                   score: "Score", best: "New best", island: island, age: age)
            UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10, style: .continuous)
                .fill(.black)
                .frame(width: island.width, height: island.height)
            if label {
                Text("\(scene.name)   \(scene.show.acts.map { "\($0)" }.joined(separator: " + "))   \(String(format: "%.2f", age)) s")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle((scene.light ? Color.black : Color.white).opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(8)
            }
        }
        .frame(width: ShowPreview.stage.width, height: ShowPreview.stage.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }
}
