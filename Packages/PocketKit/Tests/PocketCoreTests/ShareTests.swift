// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import XCTest
@testable import PocketCore

/// What a message becomes when it leaves the app.
final class ShareTests: XCTestCase {
    private func printed(_ md: String) -> String {
        guard case let .paragraph(a)? = MarkdownDoc.parse(md).first?.spellingLinks else { return "" }
        return String(a.characters)
    }

    func testALinksAddressIsSpelledOut() {
        XCTAssertEqual(printed("看[说明](https://example.com/a/b)。"), "看说明 (example.com/a/b)。")
        XCTAssertEqual(printed("写信给[我](mailto:hi@example.com)"), "写信给我 (hi@example.com)")
        // Once, after a label of several runs.
        XCTAssertEqual(printed("[a **b** c](https://example.com)"), "a b c (example.com)")
    }

    func testAnAddressIsNotRepeated() {
        XCTAssertEqual(printed("https://example.com/x 和 [example.com](https://example.com/)"), "https://example.com/x 和 example.com")
        // A phone number is its own label.
        XCTAssertEqual(printed("[客服](tel:10086)"), "客服")
    }

    func testLinksInsideListsQuotesAndTables() {
        let md = "- [a](https://a.example)\n\n> [b](https://b.example)\n\n| [c](https://c.example) |\n|---|\n| [d](https://d.example) |"
        let blocks = MarkdownDoc.parse(md).map(\.spellingLinks)
        guard case let .list(_, items) = blocks[0], case let .paragraph(a) = items[0].blocks[0],
              case let .quote(q) = blocks[1], case let .paragraph(b) = q[0],
              case let .table(t) = blocks[2] else { return XCTFail("\(blocks)") }
        XCTAssertEqual([a, b, t.header[0], t.rows[0][0]].map { String($0.characters) },
                       ["a (a.example)", "b (b.example)", "c (c.example)", "d (d.example)"])
    }

    /// The answer row carries the words it answers, without the message that was quoted in them.
    func testAnAnswerKnowsItsQuestion() {
        let asked = ImlogEntry(seq: 1, at: "2026-12-22T01:00:00.000Z", kind: "typed",
                               text: UserQuote.compose(quote: "旧回答", text: "几点截止？"), utt_id: "m1")
        func question(_ ids: [String]?) -> String?? {
            let answer = ImlogEntry(seq: 2, at: "2026-12-22T01:00:05.000Z", speaker: "多多", kind: "answer", text: "五点", message_ids: ids)
            let rows = ThreadBuilder().build(.init(entries: [asked, answer]))
            for case let .duoduo(d) in rows { return .some(d.question) }
            return nil
        }
        XCTAssertEqual(question(["m1"]), "几点截止？")
        XCTAssertEqual(question(nil), .some(nil))
        XCTAssertEqual(question(["gone"]), .some(nil))
    }

    func testAttachmentFileName() {
        func name(_ s: String) -> String { ChannelAttachment(name: s, mime: "").fileName }
        XCTAssertEqual(name("季度报告.pdf"), "季度报告.pdf")
        XCTAssertEqual(name("../../a/b.md"), "-..-a-b.md")
        XCTAssertEqual(name(".."), "file")
        XCTAssertEqual(name(""), "file")
    }
}
