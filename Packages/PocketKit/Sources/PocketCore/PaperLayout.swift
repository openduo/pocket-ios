// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import CoreGraphics
import CoreText
import Foundation

/// Divides the parts of a message over pages of a fixed greatest height.
public enum PageFill {
    public struct Part: Equatable, Sendable {
        public var height: CGFloat
        /// Space above it, dropped at the top of a page.
        public var gap: CGFloat
        /// A heading: never the last thing on a page.
        public var leads: Bool

        public init(height: CGFloat, gap: CGFloat, leads: Bool = false) {
            self.height = height
            self.gap = gap
            self.leads = leads
        }
    }

    /// Part `index` from `from` to `to` of its height, drawn `top` below the start of the page.
    public struct Piece: Equatable, Sendable {
        public var index: Int
        public var from: CGFloat
        public var to: CGFloat
        public var top: CGFloat
    }

    /// Pages break between parts. Only a part taller than a page is divided; it begins under what
    /// came before it. `cut(index, from, limit)` says where: a place after `from` and not beyond
    /// `limit`, or nil when there is none.
    public static func pages(_ parts: [Part], room: CGFloat, cut: (Int, CGFloat, CGFloat) -> CGFloat?) -> [[Piece]] {
        var pages: [[Piece]] = []
        var page: [Piece] = []
        var used: CGFloat = 0
        func add(_ i: Int, _ from: CGFloat, _ to: CGFloat) {
            let top = page.isEmpty ? 0 : used + parts[i].gap
            page.append(Piece(index: i, from: from, to: to, top: top))
            used = top + to - from
        }
        for (i, p) in parts.enumerated() {
            if !page.isEmpty, p.height <= room, used + p.gap + p.height > room {
                // The headings right before it go to the next page with it.
                var moved: [Int] = []
                while let last = page.last, parts[last.index].leads { moved.insert(last.index, at: 0); page.removeLast() }
                if !page.isEmpty { pages.append(page) }
                page = []
                used = 0
                for m in moved { add(m, 0, parts[m].height) }
            }
            var from: CGFloat = 0
            while true {
                let left = room - (page.isEmpty ? 0 : used + p.gap)
                if p.height - from <= left { break }
                let place = left > 0 ? cut(i, from, from + left) : nil
                if place == nil, !page.isEmpty {
                    pages.append(page); page = []; used = 0
                    continue
                }
                let to = place ?? from + left
                add(i, from, to)
                pages.append(page); page = []; used = 0
                from = to
            }
            add(i, from, p.height)
        }
        if !page.isEmpty { pages.append(page) }
        return pages
    }
}

/// Wraps code by hand, so that the rest of a long line stays under its own indent, one step in.
public enum CodeWrap {
    /// A code block that has no indent of its own shows no step; this many spaces then.
    static let step = 4

    public static func wrap(_ code: String, width: CGFloat, font: CTFont) -> String {
        let lines = code.replacingOccurrences(of: "\t", with: String(repeating: " ", count: step)).components(separatedBy: "\n")
        func indent(_ s: String) -> Int { s.prefix { $0 == " " }.count }
        let own = lines.filter { !$0.allSatisfy { $0 == " " } }.map(indent).filter { $0 > 0 }.min() ?? step
        let space = measure(" ", font)
        return lines.map { line in
            let whole = attributed(line, font)
            let n = whole.length
            guard CTLineGetTypographicBounds(CTLineCreateWithAttributedString(whole), nil, nil, nil) > Double(width) else { return line }
            // A very deep line keeps at least half the width for its text.
            let deep = min(indent(line) + own, Int(width / 2 / space))
            let setter = CTTypesetterCreateWithAttributedString(whole)
            let text = line as NSString
            var out: [String] = []
            var at = 0
            while at < n {
                let room = out.isEmpty ? width : width - CGFloat(deep) * space
                var count = max(1, CTTypesetterSuggestLineBreak(setter, at, Double(room)))
                if at + count < n, isWord(text.character(at: at + count - 1)), isWord(text.character(at: at + count)) {
                    // Inside a name longer than the line: after the last sign before it, if any.
                    let mark = text.rangeOfCharacter(from: wordCharacters.inverted, options: .backwards, range: NSRange(location: at, length: count))
                    if mark.location != NSNotFound, !text.substring(with: NSRange(location: at, length: mark.location + mark.length - at)).allSatisfy({ $0 == " " }) {
                        count = mark.location + mark.length - at
                    }
                }
                let part = text.substring(with: NSRange(location: at, length: min(count, n - at)))
                at += count
                let shown = at < n ? String(part.reversed().drop { $0 == " " }.reversed()) : part
                out.append(out.isEmpty ? shown : String(repeating: " ", count: deep) + shown)
            }
            return out.joined(separator: "\n")
        }.joined(separator: "\n")
    }

    private static let wordCharacters = CharacterSet.alphanumerics

    private static func isWord(_ c: unichar) -> Bool { Unicode.Scalar(c).map(wordCharacters.contains) ?? false }

    private static func attributed(_ s: String, _ font: CTFont) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
    }

    private static func measure(_ s: String, _ font: CTFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed(s, font)), nil, nil, nil))
    }
}
