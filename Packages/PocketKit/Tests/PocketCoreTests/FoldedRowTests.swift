// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import XCTest
@testable import PocketCore

/// `folded` answer rows (shown, never replies) and turns with two replies.
final class FoldedRowTests: XCTestCase {
    private let tz = TimeZone(identifier: "Asia/Shanghai")!
    private var now: Date { ThreadBuilder.parse("2030-01-01T04:00:00.000Z")! }

    private func row(_ json: String) -> ImlogEntry? {
        ImlogEntry.decodeList([try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]]).first
    }

    private func answer(_ at: String, _ text: String, ids: [String] = [], folded: Bool? = nil) -> ImlogEntry {
        ImlogEntry(at: at, speaker: "多多", kind: "answer", text: text, unspoken: true, folded: folded, message_ids: ids)
    }

    private func final(_ text: String, ids: [String]) -> [String: Any] {
        ["type": "answer_final", "text": text, "message_ids": ids]
    }

    private func build(_ entries: [ImlogEntry], _ turn: TurnState) -> [ThreadRow] {
        ThreadBuilder(now: now, timeZone: tz).build(.init(entries: entries, turn: turn))
    }

    private let typed = ImlogEntry(at: "2030-01-01T01:00:00.000Z", kind: "typed", text: "明天几点出发", utt_id: "m1")

    // MARK: decoding

    func testFoldedDecodesFromALiveRow() {
        guard case .row(9, let f) = LiveEvent.decode(try! JSONSerialization.jsonObject(with: Data(
            #"{"type":"row","seq":9,"row":{"seq":9,"at":"a","speaker":"多多","kind":"answer","text":"x","unspoken":true,"folded":true}}"#.utf8)) as! [String: Any])
        else { return XCTFail() }
        XCTAssertEqual(f.folded, true)
        XCTAssertFalse(f.isReply)
        XCTAssertTrue(f.isAnswer)
    }

    /// Rows written before the flag, from the channel or from the on-disk cache, are replies as
    /// before.
    func testOldRowsDecodeWithoutTheFlag() throws {
        let old = row(#"{"seq":3,"at":"a","speaker":"多多","kind":"answer","text":"好","unspoken":true,"message_ids":["m1"]}"#)
        XCTAssertNil(old?.folded)
        XCTAssertEqual(old?.isReply, true)
        let cached = try JSONDecoder().decode(ImlogEntry.self, from: Data(
            #"{"at":"2026-10-07T01:00:01.000Z","speaker":"多多","kind":"answer","text":"hello"}"#.utf8))
        XCTAssertTrue(cached.isReply)
    }

    func testHistoryCacheKeepsTheFlag() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let rows = [answer("2030-01-01T01:00:00.000Z", "不插话", folded: true), answer("2030-01-01T01:00:01.000Z", "好")]
        HistoryCache(directory: dir).replace(day: "2030-01-01", entries: rows)
        XCTAssertEqual(HistoryCache(directory: dir).entries("2030-01-01"), rows)
    }

    // MARK: folded rows

    func testFoldedRowIsACollapsedNote() {
        let entries = [
            ImlogEntry(at: "2030-01-01T01:01:00.000Z", speaker: "V1", kind: "human", text: "今天好冷"),
            answer("2030-01-01T01:01:05.000Z", "不是对我说的", folded: true),
        ]
        let rows = build(entries, TurnState())
        XCTAssertFalse(rows.contains { if case .duoduo = $0 { true } else { false } })
        guard case .folded(let f) = rows.last else { return XCTFail("\(rows)") }
        XCTAssertEqual(f.text, "不是对我说的")
        XCTAssertTrue(f.id.hasPrefix("fold:"))
    }

    /// A folded row with a live reply's words neither settles nor hides that reply.
    func testFoldedRowWithTheSameWordsDoesNotHideTheLiveReply() {
        var turn = TurnState()
        turn.handle(frame: final("八点出发。", ids: []), now: ThreadBuilder.parse("2030-01-01T01:01:04.000Z")!)
        let folded = answer("2030-01-01T01:01:05.000Z", "八点出发。", folded: true)
        XCTAssertFalse(turn.settle(with: [folded]))
        XCTAssertEqual(turn.provisional.count, 1)
        let rows = build([folded], turn)
        XCTAssertEqual(rows.filter { if case .provisional = $0 { true } else { false } }.count, 1)
        XCTAssertEqual(rows.filter { if case .folded = $0 { true } else { false } }.count, 1)
        // Its own row settles it.
        XCTAssertTrue(turn.settle(with: [answer("2030-01-01T01:01:09.000Z", "八点出发。")]))
    }

    func testFoldedRowDoesNotEndTheWorkingBubble() {
        var t = TurnState()
        t.expect(messageID: "m1")
        XCTAssertFalse(t.endIfAnswered(in: [answer("2030-01-01T01:00:06.000Z", "没说", ids: ["m1"], folded: true)]))
        XCTAssertNotNil(t.working)
        XCTAssertTrue(t.endIfAnswered(in: [answer("2030-01-01T01:00:07.000Z", "八点出发", ids: ["m1"])]))
    }

    /// The room display's last answer is the reply, not a folded row after it.
    func testLastExchangeSkipsFoldedRows() {
        let rows = build([typed, answer("2030-01-01T01:00:05.000Z", "八点出发", ids: ["m1"]),
                          answer("2030-01-01T01:00:06.000Z", "不插话", folded: true)], TurnState())
        XCTAssertEqual(LastExchange.from(rows), LastExchange(question: "明天几点出发", mine: true, answer: "八点出发"))
    }

    // MARK: two replies in one typed turn

    /// A send and the turn's final text, each with its own `answer_final` and row, same
    /// `message_ids`: two rows in order, each settled by its own row; the turn's steps stay with
    /// the first.
    private func twoReplies(_ a: String, _ b: String) {
        var turn = TurnState()
        let t0 = ThreadBuilder.parse("2030-01-01T01:00:01.000Z")!
        turn.expect(messageID: "m1", now: t0)
        turn.handle(frame: ["type": "turn", "phase": "tool", "label": "Bash", "message_ids": ["m1"]], now: t0)
        turn.handle(frame: final(a, ids: ["m1"]), now: t0.addingTimeInterval(4))
        turn.handle(frame: final(b, ids: ["m1"]), now: t0.addingTimeInterval(5))
        XCTAssertEqual(turn.provisional.map(\.text), [a, b])
        let rowA = answer("2030-01-01T01:00:05.000Z", a, ids: ["m1"])
        let rowB = answer("2030-01-01T01:00:06.000Z", b, ids: ["m1"])

        XCTAssertTrue(turn.settle(with: [rowA]))
        XCTAssertEqual(turn.provisional.map(\.text), [b])
        var rows = build([typed, rowA], turn)
        var shown = rows.compactMap { r -> String? in
            if case .duoduo(let d) = r { return d.text }
            if case .provisional(let p, _) = r { return p.text }
            return nil
        }
        XCTAssertEqual(shown, [a, b])

        XCTAssertTrue(turn.settle(with: [rowB]))
        XCTAssertTrue(turn.provisional.isEmpty)
        rows = build([typed, rowA, rowB], turn)
        let duoduo = rows.compactMap { if case .duoduo(let d) = $0 { d } else { nil } }
        shown = duoduo.map(\.text)
        XCTAssertEqual(shown, [a, b])
        XCTAssertEqual(duoduo[0].id, "ans:m1")
        XCTAssertNotEqual(duoduo[1].id, duoduo[0].id)
        XCTAssertFalse(duoduo[0].trace.steps.isEmpty)
        XCTAssertTrue(duoduo[1].trace.steps.isEmpty)
    }

    func testTwoRepliesOfOneTurnAreShownOnceEachInOrder() {
        twoReplies("八点出发。", "路上注意安全。")
    }

    func testTwoRepliesOfOneTurnWithTheSameWordsAreShownOnceEach() {
        twoReplies("好的。", "好的。")
    }
}
