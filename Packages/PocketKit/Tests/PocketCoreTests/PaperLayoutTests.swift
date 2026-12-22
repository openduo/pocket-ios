// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import CoreText
import XCTest
@testable import PocketCore

final class PaperLayoutTests: XCTestCase {
    private func pages(_ parts: [PageFill.Part], room: CGFloat = 100) -> [[PageFill.Piece]] {
        PageFill.pages(parts, room: room) { _, _, limit in limit - 1 }
    }

    func testAPageBreaksBetweenBlocks() {
        let p = pages([.init(height: 60, gap: 0), .init(height: 30, gap: 10), .init(height: 50, gap: 10)])
        XCTAssertEqual(p, [[.init(index: 0, from: 0, to: 60, top: 0), .init(index: 1, from: 0, to: 30, top: 70)],
                           [.init(index: 2, from: 0, to: 50, top: 0)]])
    }

    func testAHeadingGoesWithWhatFollows() {
        let p = pages([.init(height: 60, gap: 0), .init(height: 10, gap: 5, leads: true), .init(height: 10, gap: 5, leads: true),
                       .init(height: 50, gap: 5)])
        XCTAssertEqual(p.map { $0.map(\.index) }, [[0], [1, 2, 3]])
        XCTAssertEqual(p[1].map(\.top), [0, 15, 30])
    }

    func testABlockTallerThanAPageIsDividedAndNothingIsLost() {
        let p = pages([.init(height: 20, gap: 0), .init(height: 10, gap: 5, leads: true), .init(height: 250, gap: 5), .init(height: 10, gap: 5)])
        XCTAssertEqual(p.map { $0.map(\.index) }, [[0, 1, 2], [2], [2], [3]])
        let pieces = p.joined().filter { $0.index == 2 }
        XCTAssertEqual(pieces.first?.from, 0)
        XCTAssertEqual(pieces.last?.to, 250)
        XCTAssertEqual(pieces.dropLast().map(\.to), pieces.dropFirst().map(\.from))
        for page in p { XCTAssertLessThanOrEqual(page.last!.top + page.last!.to - page.last!.from, 100) }
    }

    func testABlockWithNoPlaceToCutBeginsOnItsOwnPage() {
        let p = PageFill.pages([.init(height: 95, gap: 0), .init(height: 150, gap: 2)], room: 100) { _, from, limit in limit - from > 50 ? limit : nil }
        XCTAssertEqual(p.map { $0.map(\.index) }, [[0], [1], [1]])
    }

    func testALongCodeLineContinuesUnderItsIndent() {
        let font = CTFontCreateWithName("Menlo" as CFString, 10, nil)
        let em = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(
            string: "x", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])), nil, nil, nil)
        let code = "if a {\n  let value = first + second\n}"
        let wrapped = CodeWrap.wrap(code, width: em * 21.5, font: font)
        XCTAssertEqual(wrapped, "if a {\n  let value = first +\n    second\n}")
        // A name longer than the rest of its line breaks after a sign.
        XCTAssertEqual(CodeWrap.wrap("Store.shared.data(from: url)", width: em * 20.5, font: font), "Store.shared.data(\n    from: url)")
        // One long word is broken, not lost.
        let word = String(repeating: "x", count: 50)
        let parts = CodeWrap.wrap(word, width: em * 20.5, font: font).components(separatedBy: "\n")
        XCTAssertEqual(parts.map { $0.trimmingCharacters(in: .whitespaces) }.joined(), word)
        XCTAssertTrue(parts.allSatisfy { $0.count <= 20 })
        XCTAssertEqual(CodeWrap.wrap("short\n\n  line", width: 500, font: font), "short\n\n  line")
    }
}
