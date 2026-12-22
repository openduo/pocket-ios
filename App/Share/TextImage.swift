// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import PocketCore
import SwiftUI
import UIKit

/// A message as PNG files that look like a printed page, for apps that take images but not text
/// (WeChat). A message taller than one image continues on the next; nothing is left out.
@MainActor
enum TextImage {
    /// A phone's width at 3x: 1170 px, so the text is at reading size on a phone and under the
    /// 1280 px WeChat is reported to scale long images down to (docs/constants.md).
    static let width: CGFloat = 390
    static let scale: CGFloat = 3
    /// The largest texture an iPhone's GPU takes: a viewer has to scale a taller image down.
    static let maxPixelHeight = 16384

    private static let top: CGFloat = 30
    private static let bottom: CGFloat = 24

    enum Failure: Error { case render }

    /// Writes the pages into a directory of their own and returns them in order.
    static func render(_ blocks: [MarkdownDoc.Block], question: String?) throws -> [URL] {
        let renderer = ImageRenderer(content: PaperView(blocks: blocks.map(\.spellingLinks), question: question))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        var pages: [URL] = []
        var failure: Error?
        renderer.render(rasterizationScale: scale) { size, draw in
            do { pages = try write(size: size, draw: draw) } catch { failure = error }
        }
        if let failure { throw failure }
        guard !pages.isEmpty else { throw Failure.render }
        return pages
    }

    private static func write(size: CGSize, draw: (CGContext) -> Void) throws -> [URL] {
        let room = CGFloat(maxPixelHeight) / scale - top - bottom - PaperFoot.height
        let cuts = try size.height <= room ? [0, size.height] : cuts(size: size, room: room, draw: draw)
        let dir = try ShareFiles.newDirectory()
        let name = String(localized: "多多")
        return try zip(cuts, cuts.dropFirst()).enumerated().map { i, span in
            try autoreleasepool {
                let page = span.1 - span.0
                let height = top + page + bottom + PaperFoot.height
                guard let ctx = CGContext(data: nil, width: Int(width * scale), height: Int((height * scale).rounded()),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.render }
                ctx.scaleBy(x: scale, y: scale)
                ctx.setFillColor(UIColor(Palette.background).resolvedColor(with: .init(userInterfaceStyle: .light)).cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                ImageRenderer(content: PaperFoot(page: i + 1, pages: cuts.count - 1))
                    .render(rasterizationScale: scale) { _, foot in foot(ctx) }
                // The context's origin is at the bottom left, and so is the drawing's.
                ctx.translateBy(x: 0, y: PaperFoot.height + bottom - (size.height - span.1))
                ctx.clip(to: CGRect(x: 0, y: size.height - span.1, width: width, height: page))
                draw(ctx)
                guard let image = ctx.makeImage(), let png = UIImage(cgImage: image).pngData() else { throw Failure.render }
                let url = dir.appendingPathComponent(cuts.count == 2 ? "\(name).png" : "\(name)-\(i + 1).png")
                try png.write(to: url)
                return url
            }
        }
    }

    /// Where the pages begin and end, from the top. A cut falls where the drawing does not change
    /// from one row to the next, so never through a line of text, whatever the block.
    private static func cuts(size: CGSize, room: CGFloat, draw: (CGContext) -> Void) throws -> [CGFloat] {
        let w = Int(size.width), h = Int(size.height.rounded(.up))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let base = ctx.data else { throw Failure.render }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h) - size.height)
        draw(ctx)
        // Rows in memory run from the top.
        func still(_ y: Int) -> Bool { memcmp(base + y * w, base + (y - 1) * w, w) == 0 }
        var out: [CGFloat] = [0]
        while size.height - out.last! > room {
            let start = Int(out.last!), end = start + Int(room)
            // Two still rows on each side keep the cut off the edge of a letter.
            let cut = stride(from: end - 2, to: start + 2, by: -1).first { y in (y - 1...y + 2).allSatisfy(still) }
            out.append(CGFloat(cut ?? end))
        }
        return out + [size.height]
    }
}

/// Files on their way to the share sheet, under the names the receiver sees.
enum ShareFiles {
    private static let directory = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)

    /// At launch: what an earlier process shared.
    static func removeAll() { try? FileManager.default.removeItem(at: directory) }

    static func newDirectory() throws -> URL {
        let dir = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
