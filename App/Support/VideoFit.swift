// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import AVFoundation
import UIKit

/// Makes a video small enough for the channel, and reads what a video's thumbnail shows.
enum VideoFit {
    enum Failure: Error {
        /// Even the system's medium quality does not fit: what fits would be too poor to watch.
        case tooLong
        case export(String)
    }

    /// The system's sizes, largest first, with the box each fits the picture into. The last is
    /// what `AVAssetExportPresetMediumQuality` makes (measured; docs/constants.md).
    private static let presets: [(name: String, box: CGSize)] = [
        (AVAssetExportPreset1920x1080, CGSize(width: 1920, height: 1080)),
        (AVAssetExportPreset1280x720, CGSize(width: 1280, height: 720)),
        (AVAssetExportPreset960x540, CGSize(width: 960, height: 540)),
        (AVAssetExportPreset640x480, CGSize(width: 640, height: 480)),
        (AVAssetExportPresetMediumQuality, CGSize(width: 568, height: 320)),
    ]

    /// Re-encodes `file` into `to` (MP4) within `limit` bytes. The picture is the largest that still
    /// gets as many bits per pixel as the system's medium quality; the exporter is given the limit
    /// and lowers its bit rate to it. Cancelling the task cancels the export.
    static func shrink(_ file: URL, to: URL, limit: Int, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.export("no video track") }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let turned = natural.applying(transform)
        let size = CGSize(width: abs(turned.width), height: abs(turned.height))

        let medium = presets.last!
        guard let probe = AVAssetExportSession(asset: asset, presetName: medium.name) else { throw Failure.export("no session") }
        probe.outputFileType = .mp4
        let mediumBytes = Double(try await probe.estimatedOutputFileLengthInBytes)
        guard mediumBytes > 0 else { throw Failure.export("no estimate") }
        guard mediumBytes <= Double(limit) else { throw Failure.tooLong }
        let bytesPerPixel = mediumBytes / pixels(size, in: medium.box)

        for p in presets where bytesPerPixel * pixels(size, in: p.box) <= Double(limit) {
            // The exporter may slightly exceed the size it is given (AVAssetExportSession.h). Once
            // more, aiming below the limit by twice the miss; then the next size.
            var aim = limit
            for _ in 0..<2 {
                try await export(asset, preset: p.name, to: to, limit: aim, progress: progress)
                let n = DraftFiles.size(to) ?? 0
                AppLog.shared.log("video_export", ["preset": p.name, "bytes": n, "aim": aim, "limit": limit])
                guard n > 0 else { throw Failure.export("empty") }
                if n <= limit { return }
                aim = limit - 2 * (n - limit)
                guard aim > 0 else { break }
            }
        }
        try? FileManager.default.removeItem(at: to)
        throw Failure.tooLong
    }

    /// Pixels of the picture fitted into `box`, whichever way it is turned; never enlarged.
    private static func pixels(_ size: CGSize, in box: CGSize) -> Double {
        let long = max(size.width, size.height), short = min(size.width, size.height)
        guard long > 0, short > 0 else { return .infinity }
        let k = min(1, box.width / long, box.height / short)
        return long * short * k * k
    }

    private static func export(_ asset: AVAsset, preset: String, to: URL, limit: Int,
                               progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw Failure.export("no session") }
        try? FileManager.default.removeItem(at: to)
        session.outputURL = to
        session.outputFileType = .mp4
        session.fileLengthLimit = Int64(limit)
        session.shouldOptimizeForNetworkUse = true
        // Without the place it was taken.
        session.metadataItemFilter = .forSharing()
        let watch = Task {
            while !Task.isCancelled {
                progress(Double(session.progress))
                // Display only.
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { watch.cancel() }
        await withTaskCancellationHandler { await session.export() } onCancel: { session.cancelExport() }
        try Task.checkCancellation()
        guard session.status == .completed else {
            throw Failure.export(session.error.map { "\(($0 as NSError).domain) \(($0 as NSError).code)" } ?? "status \(session.status.rawValue)")
        }
    }

    /// The first frame and the length; nil when the system cannot play the file.
    static func poster(_ file: URL, maxPixel: CGFloat) async -> (image: UIImage, durationMs: Int)? {
        let asset = AVURLAsset(url: file)
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        guard let duration = try? await asset.load(.duration), duration.isNumeric,
              let frame = try? await g.image(at: .zero).image else { return nil }
        return (UIImage(cgImage: frame), Int(duration.seconds * 1000))
    }
}
