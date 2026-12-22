// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import XCTest
@testable import PocketCore

final class ThreadTailTests: XCTestCase {
    private struct Row: Identifiable { let id: String }
    private func rows(_ r: Range<Int>) -> [Row] { r.map { Row(id: "\($0)") } }
    private let page = ThreadTail.page

    func testShortThreadIsAllTail() {
        var t = ThreadTail()
        XCTAssertEqual(t.start(in: rows(0..<0)), 0)
        t.keep(rows(0..<3), atEnd: true)
        XCTAssertEqual(t.start(in: rows(0..<3)), 0)
    }

    func testNewRowsPushNoneOutAndOlderRowsStayBefore() {
        var t = ThreadTail()
        t.keep(rows(0..<(page + 5)), atEnd: true)
        XCTAssertEqual(t.start(in: rows(0..<(page + 5))), 5)
        t.keep(rows(0..<(page + 9)), atEnd: true)
        XCTAssertEqual(t.start(in: rows(0..<(page + 9))), 5)
        XCTAssertEqual(t.start(in: rows(-10..<(page + 9))), 15, "an older day was loaded")
    }

    func testALongTailIsCutOnlyAtTheEnd() {
        var t = ThreadTail()
        t.keep(rows(0..<page), atEnd: true)
        let more = rows(0..<(2 * page + 1))
        t.keep(more, atEnd: false)
        XCTAssertEqual(t.start(in: more), 0)
        t.keep(more, atEnd: true)
        XCTAssertEqual(t.start(in: more), page + 1)
    }
}
