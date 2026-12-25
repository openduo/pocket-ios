// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import XCTest
@testable import PocketCore

final class SessionViewerTests: XCTestCase {
    private func frame(_ json: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    private func event(_ json: String) throws -> SessionEvent {
        try XCTUnwrap(SessionEvent.decode(try frame(json)))
    }

    private func type(_ f: [String: Any]?) -> String? { f?["type"] as? String }

    func testDecodesSessions() throws {
        let e = try event(#"{"type":"sessions","sessions":[{"key":"k1","name":"写周报","group":"chat","status":"idle","tools":[],"last_event_at":"2026-10-15T08:00:00.000Z"},{"key":"k2","name":"新闻","group":"job","status":"idle","tools":["WebSearch"],"last_event_at":null}]}"#)
        guard case .sessions(let list) = e else { return XCTFail("\(e)") }
        XCTAssertEqual(list.map(\.key), ["k1", "k2"])
        XCTAssertEqual(list[0].group, .chat)
        XCTAssertFalse(list[0].running)
        XCTAssertNotNil(list[0].lastEvent)
        XCTAssertTrue(list[1].running)
        XCTAssertNil(list[1].lastEventAt)
        XCTAssertTrue(SessionSummary(key: "k", name: "n", group: .job, status: "running").running)
    }

    func testRejectsMalformedFrames() throws {
        XCTAssertNil(SessionEvent.decode(try frame(#"{"type":"sessions","sessions":[{"key":"k","name":"n","group":"other","status":"idle","tools":[],"last_event_at":null}]}"#)))
        XCTAssertNil(SessionEvent.decode(try frame(#"{"type":"session_rows","key":"k","rows":[{"id":"1","at":"t","kind":"note"}]}"#)))
        XCTAssertNil(SessionEvent.decode(try frame(#"{"type":"session_rows","key":"k","rows":[{"id":"1","at":"t","kind":"tool","failed":"yes"}]}"#)))
        XCTAssertNil(SessionEvent.decode(try frame(#"{"type":"sessions_error","reason":"other"}"#)))
        XCTAssertNil(SessionEvent.decode(try frame(#"{"type":"row","seq":1}"#)))
        XCTAssertTrue(SessionEvent.isViewerFrame(try frame(#"{"type":"session_rows"}"#)))
        XCTAssertFalse(SessionEvent.isViewerFrame(try frame(#"{"type":"turn"}"#)))
    }

    func testDecodesRowsAndError() throws {
        let e = try event(#"{"type":"session_rows","key":"k","initial":true,"rows":[{"id":"1","at":"2026-10-15T08:00:00Z","kind":"message","text":"hi","from":"other"},{"id":"2","at":"2026-10-15T08:00:01Z","kind":"tool","label":"mcp__srv__Read","input_summary":"{\"file_path\":\"/a/b.md\"}","failed":true}]}"#)
        guard case .rows(let key, let rows, let initial, let gap) = e else { return XCTFail("\(e)") }
        XCTAssertEqual(key, "k")
        XCTAssertTrue(initial)
        XCTAssertFalse(gap)
        XCTAssertEqual(rows[0].from, "other")
        XCTAssertEqual(rows[1].toolLine, "Read /a/b.md")
        XCTAssertTrue(rows[1].failed)
        XCTAssertEqual(try event(#"{"type":"sessions_error","reason":"forbidden"}"#), .error(.forbidden))
    }

    func testToolLineWithPlainSummary() {
        XCTAssertEqual(SessionRow(id: "1", at: "", kind: .tool, label: "Bash", inputSummary: "ls -la").toolLine, "Bash ls -la")
        XCTAssertEqual(SessionRow(id: "1", at: "", kind: .tool, label: "Bash").toolLine, "Bash")
    }

    func testWatchFrames() {
        var s = SessionViewerState()
        let w = s.openDrawer()
        XCTAssertEqual(type(w), "sessions_watch")
        XCTAssertTrue(w?["open"] is NSNull)
        XCTAssertNil(s.openDrawer())
        let o = s.open("k1")
        XCTAssertEqual(o?["open"] as? String, "k1")
        XCTAssertFalse(s.drawerOpen)
        // The drawer opened over an open session changes nothing on the wire.
        XCTAssertNil(s.openDrawer())
        XCTAssertEqual(s.open("k2")?["open"] as? String, "k2")
        XCTAssertNil(s.closeDrawer())
        XCTAssertEqual(type(s.closeSession()), "sessions_unwatch")
        XCTAssertFalse(s.watching)
        XCTAssertEqual(type(s.watchFrame), "sessions_unwatch")

        // Closing the session while the drawer is open keeps the list watched.
        _ = s.openDrawer()
        _ = s.open("k1")
        _ = s.openDrawer()
        let back = s.closeSession()
        XCTAssertEqual(type(back), "sessions_watch")
        XCTAssertTrue(back?["open"] is NSNull)
        XCTAssertEqual(type(s.closeDrawer()), "sessions_unwatch")
    }

    func testListReplacesAndIsDroppedOnLeave() {
        var s = SessionViewerState()
        let list = [SessionSummary(key: "a", name: "A", group: .chat, status: "idle"),
                    SessionSummary(key: "b", name: "B", group: .job, status: "idle")]
        XCTAssertFalse(s.apply(.sessions(list)), "not watching")
        _ = s.openDrawer()
        XCTAssertFalse(s.listed)
        XCTAssertTrue(s.apply(.sessions(list)))
        XCTAssertTrue(s.listed)
        XCTAssertFalse(s.apply(.sessions(list)))
        XCTAssertEqual(s.ordered.map(\.key), ["a", "b"])
        XCTAssertTrue(s.apply(.sessions([list[1]])))
        XCTAssertEqual(s.sessions.map(\.key), ["b"])
        XCTAssertTrue(s.apply(.error(.unavailable)))
        XCTAssertEqual(s.error, .unavailable)
        XCTAssertTrue(s.apply(.sessions(list)))
        XCTAssertNil(s.error)
        _ = s.closeDrawer()
        XCTAssertEqual(s.sessions.map(\.key), ["a", "b"], "the last list stays for the next opening")
        XCTAssertTrue(s.listed)
        _ = s.openDrawer()
        XCTAssertEqual(type(s.reset()), "sessions_unwatch")
        XCTAssertTrue(s.sessions.isEmpty)
        XCTAssertFalse(s.listed)
        XCTAssertFalse(s.watching)
    }

    func testShowRoomIsOneChange() {
        var s = SessionViewerState()
        XCTAssertNil(s.showRoom(), "not watching")
        _ = s.open("k")
        _ = s.openDrawer()
        XCTAssertEqual(type(s.showRoom()), "sessions_unwatch")
        XCTAssertFalse(s.drawerOpen)
        XCTAssertNil(s.openKey)
    }

    func testAPinnedListIsWatchedWhateverIsOpen() {
        var s = SessionViewerState()
        _ = s.openDrawer()
        XCTAssertNil(s.setPinned(true), "already watching")
        XCTAssertFalse(s.drawerOpen, "the drawer gives way to the pinned list")
        XCTAssertNil(s.openDrawer())
        XCTAssertFalse(s.drawerOpen)
        XCTAssertNil(s.showRoom(), "the room is shown already")
        _ = s.open("k")
        // Unfolding and folding back keep the session open and change nothing on the wire.
        XCTAssertNil(s.setPinned(false))
        XCTAssertEqual(s.openKey, "k")
        XCTAssertNil(s.setPinned(true))
        XCTAssertEqual(type(s.showRoom()), "sessions_watch")
        XCTAssertTrue(s.watching)
        XCTAssertEqual(type(s.setPinned(false)), "sessions_unwatch")
        XCTAssertEqual(type(s.setPinned(true)), "sessions_watch")
    }

    func testNewActivitySinceASessionWasOpened() throws {
        func l(_ a: Int, _ b: Int, _ c: Int? = nil) -> SessionEvent {
            func s(_ k: String, _ m: Int) -> SessionSummary {
                SessionSummary(key: k, name: k, group: .chat, status: "idle", lastEventAt: String(format: "2026-10-15T08:%02d:00.000Z", m))
            }
            return .sessions([s("a", a), s("b", b)] + (c.map { [s("c", $0)] } ?? []))
        }
        func news(_ s: SessionViewerState) -> [String] { s.sessions.filter(s.hasNews).map(\.key) }
        var s = SessionViewerState()
        _ = s.setPinned(true)
        _ = s.apply(l(1, 5))
        XCTAssertEqual(news(s), [], "the first list is the starting point")
        _ = s.apply(l(6, 5, 7))
        XCTAssertEqual(news(s), ["a", "c"], "activity, and a session that appeared")
        _ = s.open("a")
        XCTAssertEqual(news(s), ["c"])
        _ = s.apply(l(8, 5, 7))
        _ = s.showRoom()
        XCTAssertEqual(news(s), ["c"], "activity while it was open was read")
        _ = s.apply(l(9, 5, 7))
        XCTAssertEqual(news(s), ["a", "c"])
        // Stored between launches; gone with the pairing.
        let stored = try JSONDecoder().decode(SeenSessions.self, from: JSONEncoder().encode(s.seen))
        var next = SessionViewerState(seen: stored)
        _ = next.openDrawer()
        _ = next.apply(l(8, 6, 7))
        XCTAssertEqual(news(next), ["b", "c"])
        _ = next.reset()
        XCTAssertEqual(next.seen, SeenSessions())
    }

    func testRowsKeepTheirPlacesWhileTheListShows() {
        func l(_ rows: [(String, Int, Bool)]) -> SessionEvent {
            .sessions(rows.map { SessionSummary(key: $0.0, name: $0.0, group: .job, status: $0.2 ? "running" : "idle",
                                                lastEventAt: String(format: "2026-10-15T08:%02d:00.000Z", $0.1)) })
        }
        func keys(_ s: SessionViewerState) -> [String] { s.ordered.map(\.key) }
        var s = SessionViewerState()
        _ = s.setPinned(true)
        _ = s.apply(l([("a", 1, false), ("b", 2, true), ("c", 3, true)]))
        XCTAssertEqual(keys(s), ["c", "b", "a"], "sorted when the list comes up")
        _ = s.apply(l([("a", 5, true), ("b", 4, true), ("c", 3, false)]))
        XCTAssertEqual(keys(s), ["c", "b", "a"], "activity moves nothing")
        XCTAssertTrue(s.ordered[2].running, "the rows themselves are current")
        _ = s.apply(l([("a", 5, true), ("b", 4, true), ("d", 1, false)]))
        XCTAssertEqual(keys(s), ["d", "b", "a"], "one gone, a new one first")
        s.returned()
        XCTAssertTrue(s.apply(l([("a", 5, true), ("b", 4, true), ("d", 1, false)])))
        XCTAssertEqual(keys(s), ["a", "b", "d"], "sorted when the app comes back")
        // Behind an opened session the drawer is closed: sorted there, so it opens in order.
        _ = s.setPinned(false)
        _ = s.open("a")
        _ = s.apply(l([("a", 5, false), ("b", 4, false), ("d", 6, true)]))
        XCTAssertEqual(keys(s), ["d", "a", "b"])
        _ = s.openDrawer()
        _ = s.apply(l([("a", 7, true), ("b", 8, true), ("d", 6, false)]))
        XCTAssertEqual(keys(s), ["d", "a", "b"])
    }

    func testALongSessionIsDrawnFromItsEnd() {
        func rows(_ r: Range<Int>) -> [SessionRow] { r.map { SessionRow(id: "\($0)", at: "t", kind: .reply) } }
        let page = ThreadTail.page
        var s = SessionViewerState()
        _ = s.open("k")
        _ = s.apply(.rows(key: "k", rows: rows(0..<(2 * page + 5)), initial: true, gap: false))
        XCTAssertEqual(s.undrawn, page + 5)
        XCTAssertEqual(s.drawn.first?.id, "row:\(page + 5)")
        _ = s.apply(.rows(key: "k", rows: rows((2 * page + 5)..<(2 * page + 9)), initial: false, gap: false))
        XCTAssertEqual(s.undrawn, page + 5, "a new row pushes none out")
        s.drawEarlier()
        XCTAssertEqual(s.undrawn, 5)
        _ = s.apply(.rows(key: "k", rows: rows(0..<(2 * page + 9)), initial: true, gap: false))
        XCTAssertEqual(s.undrawn, 5, "read again, it keeps the rows the reader had")
        s.drawEarlier()
        XCTAssertEqual(s.drawn.count, s.items.count)
        s.trimDrawn()
        XCTAssertEqual(s.drawn.count, page, "at the end, only the latest rows stay")
        let steps = (0..<(3 * page)).map { SessionRow(id: "t\($0)", at: "t", kind: .tool, label: "Bash") }
        _ = s.apply(.rows(key: "k", rows: steps, initial: true, gap: false))
        XCTAssertEqual(s.undrawn, 0, "folded steps are one row")
        _ = s.open("short")
        _ = s.apply(.rows(key: "short", rows: rows(0..<3), initial: true, gap: false))
        XCTAssertEqual(s.undrawn, 0)
    }

    func testANotificationThatSaysNothingIsLeftOut() {
        func notify(_ id: String, _ text: String?, from: String? = nil, label: String? = nil) -> SessionThreadItem {
            .row(SessionRow(id: id, at: "t", kind: .notify, text: text, from: from, fromLabel: label))
        }
        func tool(_ id: String) -> SessionThreadItem { .row(SessionRow(id: id, at: "t", kind: .tool, label: "Bash")) }
        let items = [tool("1"), notify("2", ""), tool("3"), notify("4", " \n", from: "k"), tool("5"),
                     notify("6", nil, from: "job:a"), notify("7", "", label: "a"), notify("8", "x")]
        XCTAssertEqual(SessionDisplayItem.fold(items, open: "k").map(\.id), ["steps:1", "row:6", "row:7", "row:8"])
        let quoted = SessionThreadItem.row(SessionRow(id: "9", at: "t", kind: .notify, text: "", quote: "q"))
        XCTAssertEqual(SessionDisplayItem.fold([quoted]).map(\.id), ["row:9"])
    }

    func testANotificationIsPreviewedByItsFirstLine() {
        func preview(_ t: String?) -> String? { SessionRow(id: "1", at: "t", kind: .notify, text: t).preview }
        XCTAssertEqual(preview("\n  \n  first \nsecond"), "first")
        XCTAssertNil(preview(" \n"))
        XCTAssertNil(preview(nil))
        XCTAssertEqual(SessionRow(id: "1", at: "t", kind: .notify, text: "", quote: "q").preview, "q")
    }

    func testTheToolInUse() {
        XCTAssertEqual(SessionSummary(key: "k", name: "n", group: .job, status: "running", tools: ["Read", "mcp__srv__Search"]).tool, "Search")
        XCTAssertNil(SessionSummary(key: "k", name: "n", group: .job, status: "running").tool)
    }

    func testThreadRows() {
        var s = SessionViewerState()
        _ = s.open("k")
        func row(_ id: String, _ kind: SessionRow.Kind = .reply, failed: Bool = false) -> SessionRow {
            SessionRow(id: id, at: "2026-10-15T08:00:00Z", kind: kind, text: id, failed: failed)
        }
        XCTAssertFalse(s.apply(.rows(key: "other", rows: [row("x")], initial: true, gap: false)))
        XCTAssertFalse(s.loaded)
        XCTAssertTrue(s.apply(.rows(key: "k", rows: [row("1"), row("2", .tool)], initial: true, gap: false)))
        XCTAssertTrue(s.loaded)
        XCTAssertEqual(s.items.map(\.id), ["row:1", "row:2"])
        // An overlapping window and a later failure of a shown step replace in place.
        XCTAssertTrue(s.apply(.rows(key: "k", rows: [row("2", .tool, failed: true), row("3")], initial: false, gap: false)))
        XCTAssertEqual(s.items.map(\.id), ["row:1", "row:2", "row:3"])
        guard case .row(let r2) = s.items[1] else { return XCTFail() }
        XCTAssertTrue(r2.failed)
        XCTAssertTrue(s.apply(.rows(key: "k", rows: [row("5")], initial: false, gap: true)))
        XCTAssertEqual(s.items.map(\.id), ["row:1", "row:2", "row:3", "gap:5", "row:5"])
        // A new initial window replaces the thread.
        XCTAssertTrue(s.apply(.rows(key: "k", rows: [], initial: true, gap: false)))
        XCTAssertTrue(s.items.isEmpty)
        XCTAssertTrue(s.loaded)
        // Rows are released when the session is left.
        _ = s.apply(.rows(key: "k", rows: [row("9")], initial: false, gap: false))
        _ = s.closeSession()
        XCTAssertTrue(s.items.isEmpty)
        XCTAssertFalse(s.loaded)
        XCTAssertNil(s.openKey)
    }

    func testSourceRunningAndOrder() {
        func s(_ key: String, _ status: String = "idle", _ at: String? = nil) -> SessionSummary {
            SessionSummary(key: key, name: key, group: key.hasPrefix("job:") ? .job : .chat, status: status, lastEventAt: at)
        }
        XCTAssertEqual(s("lark:oc_1:x").source, .feishu)
        XCTAssertEqual(s("ambient:pocket:x").source, .room)
        XCTAssertEqual(s("job:scan.1").source, .job)
        XCTAssertEqual(s("tether:grok").source, .other("tether"))
        XCTAssertEqual(s("plain").source, .other(""))
        XCTAssertTrue(s("job:a.1", "active").running)
        let ordered = [s("lark:old", "idle", "2026-10-14T00:00:00.000Z"), s("lark:never"),
                       s("lark:new", "idle", "2026-10-15T00:00:00.000Z"), s("lark:busy", "running", "2026-10-01T00:00:00.000Z")]
            .sorted(by: SessionSummary.byActivity).map(\.key)
        XCTAssertEqual(ordered, ["lark:busy", "lark:new", "lark:old", "lark:never"])
    }

    func testToolRowsFoldIntoSteps() {
        func r(_ id: String, _ kind: SessionRow.Kind) -> SessionThreadItem { .row(SessionRow(id: id, at: "t", kind: kind)) }
        let shown = SessionDisplayItem.fold([r("1", .message), r("2", .tool), r("3", .tool), .gap(id: "g"), r("4", .tool), r("5", .reply)])
        XCTAssertEqual(shown.map(\.id), ["row:1", "steps:2", "gap:g", "steps:4", "row:5"])
        guard case .steps(_, let rows) = shown[1] else { return XCTFail("\(shown)") }
        XCTAssertEqual(rows.map(\.id), ["2", "3"])
    }

    func testATurnSaysHowLongItTook() {
        func r(_ id: String, _ kind: SessionRow.Kind, _ second: Int, text: String? = "x", label: String? = nil, to: String? = nil) -> SessionThreadItem {
            .row(SessionRow(id: id, at: String(format: "2026-10-15T08:00:%02dZ", second), kind: kind, text: text, label: label, to: to))
        }
        func took(_ items: [SessionThreadItem]) -> [String: TimeInterval] {
            var out: [String: TimeInterval] = [:]
            for case .row(let r) in SessionDisplayItem.fold(items) where r.kind == .reply { out[r.id] = r.took ?? -1 }
            return out
        }
        XCTAssertEqual(took([
            r("m0", .message, 0), r("a0", .reply, 1),  // the first turn may have begun earlier
            r("m1", .message, 2), r("m1b", .message, 4), r("s1", .reply, 5, to: "feishu"), r("a1", .reply, 8),
            r("m2", .message, 10), r("k", .tool, 11, label: "mcp__aladuo__Skip"),
            r("m3", .notify, 20), r("i", .system, 21, label: "interrupted"),
            r("m4", .message, 30), r("a4", .reply, 33),
            r("j", .system, 40, label: "start"), r("a5", .reply, 45),
            r("c", .message, 46, text: "/model x"), r("cr", .system, 46, text: "/model ok"), r("m7", .message, 47), r("a7", .reply, 49),
            .gap(id: "g"), r("m6", .message, 50), r("a6", .reply, 52),
        ]), ["a0": -1, "s1": -1, "a1": 6, "a4": 3, "a5": 5, "a7": 2, "a6": -1], "-1: not known")
    }

    func testStepsThatActOutsideTheTurnStandAlone() {
        func t(_ id: String, _ label: String) -> SessionThreadItem { .row(SessionRow(id: id, at: "t", kind: .tool, label: label)) }
        func reply(_ id: String, text: String = "", to: String? = nil, files: [String] = []) -> SessionThreadItem {
            .row(SessionRow(id: id, at: "t", kind: .reply, text: text, to: to, files: files))
        }
        XCTAssertEqual(SessionDisplayItem.fold([
            t("1", "Bash"), t("2", "read"), t("3", "mcp__aladuo__Notify"), t("4", "Bash"), t("5", "Skip"),
            reply("6", text: "hi", to: "feishu"), reply("7"), reply("8", to: "feishu", files: ["a.png"]),
        ]).map(\.id), ["steps:1", "steps:3", "steps:4", "row:6", "row:8", "steps:5"],
        "what was sent with a skip reads before it, and an empty answer is left out")
    }

    func testStepsAreCountedBySort() {
        let rows = ["Bash", "Read", "run_command", "mcp__x__y", "Grep", "Write"].map { SessionRow(id: $0, at: "t", kind: .tool, label: $0) }
        let tally = SessionRow.tally(rows)
        XCTAssertEqual(tally.map(\.work), [.command, .read, .other, .search, .edit])
        XCTAssertEqual(tally.map(\.count), [2, 1, 1, 1, 1])
    }

    func testSentRowsAndErrorsDecode() throws {
        let e = try event(#"{"type":"session_rows","key":"k","rows":[{"id":"1","at":"t","kind":"reply","text":"","to":"feishu:team oc_1","files":["a.png"]},{"id":"2","at":"t","kind":"tool","label":"Bash","failed":true,"error":"exit 1: no"}]}"#)
        guard case .rows(_, let rows, _, _) = e else { return XCTFail() }
        XCTAssertEqual(rows[0].to, "feishu:team oc_1")
        XCTAssertEqual(rows[0].files, ["a.png"])
        XCTAssertEqual(rows[1].error, "exit 1: no")
    }

    func testNotifyRowsAndSummaries() throws {
        let e = try event(#"{"type":"sessions","sessions":[{"key":"lark:a:b","name":"main","group":"chat","status":"idle","tools":[],"last_event_at":null,"notify":true},{"key":"job:x.1","name":"x","group":"job","status":"idle","tools":[],"last_event_at":null}]}"#)
        guard case .sessions(let list) = e else { return XCTFail("\(e)") }
        XCTAssertEqual(list.map(\.notify), [true, false])
        let rows = try event(#"{"type":"session_rows","key":"lark:a:b","rows":[{"id":"1","at":"t","kind":"notify","text":"hi","from":"job:x.1","from_label":"随身 · phone"}]}"#)
        guard case .rows(_, let r, _, _) = rows else { return XCTFail("\(rows)") }
        XCTAssertEqual(r[0].kind, .notify)
        XCTAssertEqual(r[0].fromLabel, "随身 · phone")
        XCTAssertNil(SessionEvent.decode(try frame(#"{"type":"session_rows","key":"k","rows":[{"id":"1","at":"t","kind":"notify","from_label":3}]}"#)))
        let group = try event(#"{"type":"session_rows","key":"k","rows":[{"id":"1","at":"t","kind":"message","text":"hi","from_label":"Ann","quote":"q","note":"n"}]}"#)
        guard case .rows(_, let g, _, _) = group else { return XCTFail() }
        XCTAssertEqual(g, [SessionRow(id: "1", at: "t", kind: .message, text: "hi", fromLabel: "Ann", quote: "q", note: "n")])
        XCTAssertNil(SessionEvent.decode(try frame(#"{"type":"session_rows","key":"k","rows":[{"id":"1","at":"t","kind":"message","quote":3}]}"#)))
    }

    func testNotifySendAndResult() throws {
        var st = SessionViewerState()
        _ = st.open("lark:a:b")
        _ = st.apply(.sessions([SessionSummary(key: "lark:a:b", name: "main", group: .chat, status: "idle", notify: true),
                                SessionSummary(key: "job:x.1", name: "x", group: .job, status: "idle")]))
        XCTAssertNil(st.notify("   ", id: "n0"))
        let f = try XCTUnwrap(st.notify(" 数据更新了 ", id: "n1"))
        XCTAssertEqual(f["type"] as? String, "session_notify")
        XCTAssertEqual(f["key"] as? String, "lark:a:b")
        XCTAssertEqual(f["text"] as? String, "数据更新了")
        XCTAssertNil(st.notify("again", id: "n2"), "one in flight at a time")
        XCTAssertFalse(st.apply(try event(#"{"type":"session_notify_result","id":"other","ok":true}"#)))
        XCTAssertTrue(st.apply(try event(#"{"type":"session_notify_result","id":"n1","ok":false,"reason":"not_notifiable"}"#)))
        XCTAssertEqual(st.notifyOutcome, .failed(.notNotifiable))
        XCTAssertNil(st.pendingNotify)
        XCTAssertEqual(st.notifyKey, "lark:a:b")
        _ = st.open("job:x.1")
        XCTAssertNil(st.notify("hi", id: "n3"), "a job that does not take notifications")
        XCTAssertTrue(SessionEvent.isViewerFrame(["type": "session_notify_result"]))
    }

    func testLostConnectionSettlesThePendingNotify() throws {
        var st = SessionViewerState()
        _ = st.open("lark:a:b")
        _ = st.apply(.sessions([SessionSummary(key: "lark:a:b", name: "main", group: .chat, status: "idle", notify: true)]))
        _ = try XCTUnwrap(st.notify("hi", id: "n1"))
        st.dropPendingNotify()
        XCTAssertNil(st.pendingNotify)
        XCTAssertEqual(st.notifyOutcome, .failed(.failed))
        XCTAssertFalse(st.apply(try event(#"{"type":"session_notify_result","id":"n1","ok":true}"#)), "a late result is ignored")
        XCTAssertNotNil(st.notify("again", id: "n2"), "another can be sent")
    }
}
