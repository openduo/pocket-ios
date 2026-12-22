// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import ImageIO
import PocketCore
import SwiftUI
import UIKit

/// A message as PNG files that look like a printed page, for apps that take images but not text
/// (WeChat). A message taller than one image continues on the next; nothing is left out.
@MainActor
enum TextImage {
    /// A phone's width at 3x: 1170 px, so the text is at reading size on a phone and under the
    /// 1280 px WeChat is reported to scale long images down to (docs/constants.md).
    nonisolated static let width: CGFloat = 390
    nonisolated static let scale: CGFloat = 3
    /// The largest texture an iPhone's GPU takes: a viewer has to scale a taller image down.
    nonisolated static let maxPixelHeight = 16384

    private static let top: CGFloat = 36
    private static let bottom: CGFloat = 32

    enum Failure: Error { case render }

    /// A picture that belongs to the message; no image when it could not be loaded.
    struct Picture {
        var name: String
        var image: UIImage?

        /// Decoded at the size it is printed.
        init(name: String, file: URL?) {
            self.name = name
            guard let file, let src = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                  let w = p[kCGImagePropertyPixelWidth] as? CGFloat, let h = p[kCGImagePropertyPixelHeight] as? CGFloat,
                  w > 0, h > 0 else { return }
            // Either side may be the width once the picture is turned upright.
            let across = PaperView.textWidth * TextImage.scale
            image = downsampled(file, maxPixel: across * max(w, h) / min(w, h))
        }
    }

    /// Writes the pages into a directory of their own and returns them in order.
    static func render(_ blocks: [MarkdownDoc.Block], question: String?, pictures: [Picture] = []) throws -> [URL] {
        var parts: [PaperView.Part] = question.map { [.question($0)] } ?? []
        parts += blocks.map { .block($0.spellingLinks) }
        parts += pictures.map { .picture($0) }
        let drawings = parts.map { p in
            let r = ImageRenderer(content: PaperView(part: p))
            r.proposedSize = ProposedViewSize(width: width, height: nil)
            return r
        }
        var sizes: [CGSize] = []
        for d in drawings { d.render(rasterizationScale: scale) { size, _ in sizes.append(size) } }
        guard !parts.isEmpty, sizes.count == parts.count else { throw Failure.render }

        let room = CGFloat(maxPixelHeight) / scale - top - bottom - PaperFoot.height
        var failure: Error?
        let pages = PageFill.pages(parts.indices.map { i in
            .init(height: sizes[i].height, gap: parts[i].gap(after: i > 0 ? parts[i - 1] : nil), leads: parts[i].leads)
        }, room: room) { i, from, limit in
            var at: CGFloat?
            drawings[i].render(rasterizationScale: 1) { size, draw in
                do { at = try cut(size: size, from: from, limit: limit, draw: draw) } catch { failure = error }
            }
            return at
        }
        if let failure { throw failure }

        let dir = try ShareFiles.newDirectory()
        let name = String(localized: "多多")
        return try pages.enumerated().map { i, page in
            try autoreleasepool {
                let last = page[page.count - 1]
                let height = top + last.top + last.to - last.from + bottom + PaperFoot.height
                guard let ctx = CGContext(data: nil, width: Int(width * scale), height: Int((height * scale).rounded()),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.render }
                ctx.scaleBy(x: scale, y: scale)
                ctx.setFillColor(UIColor(Palette.background).resolvedColor(with: .init(userInterfaceStyle: .light)).cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                ImageRenderer(content: PaperFoot(page: i + 1, pages: pages.count))
                    .render(rasterizationScale: scale) { _, foot in foot(ctx) }
                for p in page {
                    ctx.saveGState()
                    // The context's origin is at the bottom left, and so is the drawing's.
                    ctx.clip(to: CGRect(x: 0, y: height - top - p.top - (p.to - p.from), width: width, height: p.to - p.from))
                    ctx.translateBy(x: 0, y: height - top - p.top + p.from - sizes[p.index].height)
                    drawings[p.index].render(rasterizationScale: scale) { _, draw in draw(ctx) }
                    ctx.restoreGState()
                }
                guard let image = ctx.makeImage(), let png = UIImage(cgImage: image).pngData() else { throw Failure.render }
                let url = dir.appendingPathComponent(pages.count == 1 ? "\(name).png" : "\(name)-\(i + 1).png")
                try png.write(to: url)
                return url
            }
        }
    }

    /// Where to divide a block that is taller than a page: the lowest place up to `limit` where the
    /// drawing does not change from one row to the next, so never through a line of text.
    private static func cut(size: CGSize, from: CGFloat, limit: CGFloat, draw: (CGContext) -> Void) throws -> CGFloat? {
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
        // Two still rows on each side keep the cut off the edge of a letter.
        return stride(from: Int(limit) - 2, to: Int(from) + 2, by: -1).first { y in (y - 1...y + 2).allSatisfy(still) }.map { CGFloat($0) }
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
