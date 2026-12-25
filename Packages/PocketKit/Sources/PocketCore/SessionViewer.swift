// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import Foundation

/// A session in the viewer's list (`AmbientSessionSummary`).
public struct SessionSummary: Identifiable, Equatable, Sendable {
    public enum Group: String, Equatable, Sendable {
        case chat
        case job
    }

    public var key: String
    public var name: String
    public var group: Group
    /// The daemon's status word (for example `idle`, `running`).
    public var status: String
    /// Tools running right now; empty when none.
    public var tools: [String]
    public var lastEventAt: String?
    /// The session accepts a notification: a chat session, or a job kept alive between runs.
    public var notify: Bool

    public init(key: String, name: String, group: Group, status: String, tools: [String] = [], lastEventAt: String? = nil,
                notify: Bool = false) {
        self.key = key
        self.name = name
        self.group = group
        self.status = status
        self.tools = tools
        self.lastEventAt = lastEventAt
        self.notify = notify
    }

    public var id: String { key }

    /// A tool runs, or the daemon says the session runs (`running`, or `active` for a job).
    public var running: Bool { !tools.isEmpty || ["running", "active"].contains(status.lowercased()) }

    /// Where the session lives, from its key's prefix (`lark:…`, `job:…`).
    public enum Source: Equatable, Sendable {
        case feishu
        case room
        case job
        case other(String)
    }

    public var source: Source {
        let parts = key.split(separator: ":", maxSplits: 1)
        let prefix = parts.count == 2 ? String(parts[0]) : ""
        switch prefix {
        case "lark", "feishu": return .feishu
        case "ambient": return .room
        case "job": return .job
        default: return .other(prefix)
        }
    }

    /// The tool in use, by its short name; nil while none runs.
    public var tool: String? { tools.last.map(ToolLine.displayName) }

    /// List order: running first, then the latest activity; never-active sessions last.
    static func byActivity(_ a: SessionSummary, _ b: SessionSummary) -> Bool {
        if a.running != b.running { return a.running }
        return (a.lastEvent ?? .distantPast) > (b.lastEvent ?? .distantPast)
    }

    public var lastEvent: Date? { lastEventAt.flatMap(ThreadBuilder.parse) }

    static func decode(_ o: [String: Any]) -> SessionSummary? {
        guard let key = o["key"] as? String, let name = o["name"] as? String,
              let group = (o["group"] as? String).flatMap(Group.init(rawValue:)),
              let status = o["status"] as? String, let tools = o["tools"] as? [String] else { return nil }
        let last = o["last_event_at"]
        guard last == nil || last is NSNull || last is String else { return nil }
        if let n = o["notify"], !(n is Bool) { return nil }
        return SessionSummary(key: key, name: name, group: group, status: status, tools: tools, lastEventAt: last as? String,
                              notify: o["notify"] as? Bool ?? false)
    }
}

/// One row of an opened session (`AmbientSessionRow`).
public struct SessionRow: Identifiable, Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        /// A message that entered the session; `from` names the sending session.
        case message
        /// The session's answer (Markdown), or with `to` a message it sent into a chat.
        case reply
        /// A tool step: `label` the tool name, `inputSummary` its input.
        case tool
        /// A command receipt, a job start (`label` `start`) or a stopped turn (`interrupted`).
        case system
        /// A notification delivered from elsewhere: `from` the sending session, `fromLabel` the
        /// sender as it named itself, or who wrote a forwarded message.
        case notify
    }

    public var id: String
    public var at: String
    public var kind: Kind
    public var text: String?
    public var from: String?
    public var label: String?
    public var inputSummary: String?
    public var failed: Bool
    /// The sender by name. On a `message`, who wrote it in a group chat.
    public var fromLabel: String?
    /// The message this one answers.
    public var quote: String?
    /// What the channel added for the agent.
    public var note: String?
    /// The line of a failed tool's error that says why.
    public var error: String?
    /// The chat a `reply` was sent into with the channel's send command; nil for an answer.
    public var to: String?
    /// The names of the files sent with it.
    public var files: [String]
    /// How long the turn this `reply` ends took, when its start is among the rows (`fold`).
    public var took: TimeInterval?

    public init(id: String, at: String, kind: Kind, text: String? = nil, from: String? = nil, label: String? = nil,
                inputSummary: String? = nil, failed: Bool = false, fromLabel: String? = nil,
                quote: String? = nil, note: String? = nil, error: String? = nil, to: String? = nil, files: [String] = []) {
        self.error = error
        self.to = to
        self.files = files
        self.fromLabel = fromLabel
        self.quote = quote
        self.note = note
        self.id = id
        self.at = at
        self.kind = kind
        self.text = text
        self.from = from
        self.label = label
        self.inputSummary = inputSummary
        self.failed = failed
    }

    public var date: Date? { ThreadBuilder.parse(at) }

    /// A tool row as the room thread's step line: `<name> <summary>` (`ToolLine`).
    public var toolLine: String {
        TurnState.Step(name: ToolLine.displayName(label ?? ""), summary: ToolLine.summarize(inputSummary)).line
    }

    /// The first line with something on it, of the text or else of what it answers: what a folded
    /// notification shows.
    public var preview: String? {
        [text, quote].lazy.compactMap { $0 }.flatMap { $0.split(whereSeparator: \.isNewline) }
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    static func decode(_ o: [String: Any]) -> SessionRow? {
        guard let id = o["id"] as? String, let at = o["at"] as? String,
              let kind = (o["kind"] as? String).flatMap(Kind.init(rawValue:)) else { return nil }
        for k in ["text", "from", "label", "input_summary", "from_label", "quote", "note", "error", "to"] where o[k] != nil && !(o[k] is String) { return nil }
        if let f = o["failed"], !(f is Bool) { return nil }
        if let f = o["files"], !(f is [String]) { return nil }
        return SessionRow(id: id, at: at, kind: kind, text: o["text"] as? String, from: o["from"] as? String,
                          label: o["label"] as? String, inputSummary: o["input_summary"] as? String,
                          failed: o["failed"] as? Bool ?? false, fromLabel: o["from_label"] as? String,
                          quote: o["quote"] as? String, note: o["note"] as? String, error: o["error"] as? String,
                          to: o["to"] as? String, files: o["files"] as? [String] ?? [])
    }

    /// What a tool step did, for the line a run of steps folds into.
    public enum Work: Hashable, Sendable {
        case command, read, edit, search, other
    }

    /// By the names the runtimes record, whatever their case.
    public var work: Work {
        switch (label ?? "").lowercased() {
        case "bash", "run_terminal_command", "run_command": .command
        case "read", "read_file": .read
        case "edit", "multiedit", "write", "notebookedit", "search_replace", "edit_file", "write_file": .edit
        case "grep", "glob", "find", "websearch", "web_search", "search_web": .search
        default: .other
        }
    }

    /// One of duoduo's own tools: it acts outside the turn, so its step is never folded away.
    public var ownTool: String? {
        guard kind == .tool, let label else { return nil }
        let prefix = "mcp__aladuo__"
        let name = label.hasPrefix(prefix) ? String(label.dropFirst(prefix.count)) : label
        return ["Notify", "RemindDuoduo", "ManageJob", "QueueOutboundAttachment", "Skip"].contains(name) ? name : nil
    }

    /// The session ended its turn without an answer.
    public var skips: Bool { ownTool == "Skip" && !failed }

    /// Steps of each sort, in the order each first came.
    public static func tally(_ steps: [SessionRow]) -> [(work: Work, count: Int)] {
        var out: [(work: Work, count: Int)] = []
        for s in steps {
            if let i = out.firstIndex(where: { $0.work == s.work }) { out[i].count += 1 } else { out.append((s.work, 1)) }
        }
        return out
    }
}

/// Why a notification was not delivered (`session_notify_result`).
public enum NotifyFailure: String, Equatable, Sendable {
    /// The device lacks the `notify` scope.
    case forbidden
    /// The session does not take notifications.
    case notNotifiable = "not_notifiable"
    /// The daemon no longer has the session.
    case notFound = "not_found"
    case failed
}

public enum NotifyOutcome: Equatable, Sendable {
    case sent
    case failed(NotifyFailure)
}

/// The uplink frame that sends a notification to session `key`; `id` correlates the result.
public func sessionNotifyFrame(id: String, key: String, text: String) -> [String: Any] {
    ["type": "session_notify", "id": id, "key": key, "text": text]
}

/// Why the viewer is not available on this connection (`sessions_error`).
public enum SessionsError: String, Equatable, Sendable {
    /// The device lacks the `sessions` scope.
    case forbidden
    /// The daemon could not be read; the channel keeps trying.
    case unavailable
}

/// The session viewer's downlink frames on `/live`.
public enum SessionEvent: Equatable, Sendable {
    /// The whole list; it replaces the shown one.
    case sessions([SessionSummary])
    /// Rows of the open session. `initial`: the window read when it was opened (replaces the
    /// thread). `gap`: the daemon skipped events before these rows.
    case rows(key: String, rows: [SessionRow], initial: Bool, gap: Bool)
    case error(SessionsError)
    /// The channel's answer to a `session_notify`; `reason` is nil when it was delivered.
    case notifyResult(id: String, reason: NotifyFailure?)

    /// Decodes a viewer frame; nil for any other frame or a malformed one.
    public static func decode(_ f: [String: Any]) -> SessionEvent? {
        switch f["type"] as? String {
        case "sessions":
            guard let arr = f["sessions"] as? [[String: Any]] else { return nil }
            let list = arr.compactMap(SessionSummary.decode)
            return list.count == arr.count ? .sessions(list) : nil
        case "session_rows":
            guard let key = f["key"] as? String, let arr = f["rows"] as? [[String: Any]] else { return nil }
            let rows = arr.compactMap(SessionRow.decode)
            guard rows.count == arr.count else { return nil }
            return .rows(key: key, rows: rows, initial: f["initial"] as? Bool ?? false, gap: f["gap"] as? Bool ?? false)
        case "sessions_error":
            return (f["reason"] as? String).flatMap(SessionsError.init(rawValue:)).map { .error($0) }
        case "session_notify_result":
            guard let id = f["id"] as? String, let ok = f["ok"] as? Bool else { return nil }
            if ok { return .notifyResult(id: id, reason: nil) }
            return (f["reason"] as? String).flatMap(NotifyFailure.init(rawValue:)).map { .notifyResult(id: id, reason: $0) }
        default:
            return nil
        }
    }

    /// Whether a frame type belongs to the viewer (so it is not handed to the room thread).
    public static func isViewerFrame(_ f: [String: Any]) -> Bool {
        ["sessions", "session_rows", "sessions_error", "session_notify_result"].contains(f["type"] as? String ?? "")
    }
}

/// One item of an opened session's thread.
public enum SessionThreadItem: Identifiable, Equatable, Sendable {
    case row(SessionRow)
    /// The daemon skipped events here (「此处有未显示的事件」).
    case gap(id: String)

    public var id: String {
        switch self {
        case .row(let r): "row:" + r.id
        case .gap(let id): "gap:" + id
        }
    }
}

/// How far each session was read on this phone, to mark the ones with new activity since. Stored
/// by the app; times are the daemon's, so the phone's clock does not matter.
public struct SeenSessions: Codable, Equatable, Sendable {
    /// The latest activity in the first list this phone got: nothing before it counts as new.
    public private(set) var since: Date?
    private var read: [String: Date] = [:]

    public init() {}

    /// A list arrived while `open` was being read.
    mutating func listed(_ sessions: [SessionSummary], open: String?) {
        if since == nil { since = sessions.compactMap(\.lastEvent).max() ?? .distantPast }
        if let s = sessions.first(where: { $0.key == open }) { opened(s) }
    }

    mutating func opened(_ s: SessionSummary) {
        guard let at = s.lastEvent, at > (read[s.key] ?? .distantPast) else { return }
        read[s.key] = at
    }

    func isNew(_ s: SessionSummary) -> Bool {
        guard let at = s.lastEvent, let since else { return false }
        return at > (read[s.key] ?? since)
    }
}

/// The viewer's state: what the list and the opened session show, and which watch frame the
/// channel must have. Pure; the app sends the frames it returns on `/live`.
///
/// The channel watches while the list is on screen (the drawer is open, or the layout pins it) or
/// a session is open: `sessions_watch` with the open key (or null), sent again whenever that
/// changes and after every `/live` reconnect; `sessions_unwatch` once none is. An opened session's
/// rows live here only while it is open.
public struct SessionViewerState: Equatable, Sendable {
    public private(set) var drawerOpen = false
    /// The layout keeps the list on screen beside the conversation, so there is no drawer.
    public private(set) var pinned = false
    public private(set) var openKey: String?
    public private(set) var seen: SeenSessions
    public private(set) var sessions: [SessionSummary] = []
    /// A list arrived since the watch started (an empty list is then "no sessions").
    public private(set) var listed = false
    /// The open session's thread, oldest first.
    public private(set) var items: [SessionThreadItem] = []
    /// `items` with the steps folded.
    private var folded: [SessionDisplayItem] = []
    /// The rows drawn. The view lays out every one of them for real (estimated heights left long
    /// sessions blank), so a session opens with its latest rows and the reader asks for earlier ones.
    private var tail = ThreadTail()
    /// The open session's initial window arrived.
    public private(set) var loaded = false
    public private(set) var error: SessionsError?
    /// A notification sent and not yet answered (its correlation id).
    public private(set) var pendingNotify: String?
    /// The last answered notification. Cleared by the next send.
    public private(set) var notifyOutcome: NotifyOutcome?
    /// The session the pending or last answered notification went to.
    public private(set) var notifyKey: String?

    public init(seen: SeenSessions = SeenSessions()) { self.seen = seen }

    /// Sends `text` to the open session when it takes notifications; returns the frame, or nil
    /// when nothing may be sent (no session open, it does not accept, empty text, one in flight).
    public mutating func notify(_ text: String, id: String) -> [String: Any]? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let s = openSession, s.notify, !body.isEmpty, pendingNotify == nil else { return nil }
        pendingNotify = id
        notifyOutcome = nil
        notifyKey = s.key
        return sessionNotifyFrame(id: id, key: s.key, text: body)
    }

    /// The connection that would carry the result is gone: settle the send as failed, as the
    /// page does, so another can be sent. It may still have been delivered.
    public mutating func dropPendingNotify() {
        guard pendingNotify != nil else { return }
        pendingNotify = nil
        notifyOutcome = .failed(.failed)
    }

    public var watching: Bool { drawerOpen || pinned || openKey != nil }

    /// The list as shown. Rows keep their places while the list is on screen, so none moves under
    /// the reader's finger: running sessions report activity all the time, and sorting on every
    /// report shuffled them. Sorted when the list comes up; a session that appears later goes first.
    public private(set) var ordered: [SessionSummary] = []
    /// The next list sorts even though the list is on screen: what it shows may be old.
    private var sortNext = true

    private var listShown: Bool { drawerOpen || pinned }

    private mutating func arrange() {
        guard listShown, !sortNext else {
            sortNext = false
            ordered = sessions.sorted(by: SessionSummary.byActivity)
            return
        }
        let now = Dictionary(sessions.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let kept = ordered.compactMap { now[$0.key] }
        let known = Set(kept.map(\.key))
        ordered = sessions.filter { !known.contains($0.key) }.sorted(by: SessionSummary.byActivity) + kept
    }

    /// The app came back to the front: the reader sees the list anew.
    public mutating func returned() { sortNext = true }

    /// How many of the oldest rows are not drawn yet.
    public var undrawn: Int { tail.start(in: folded) }
    /// The rows the thread shows.
    public var drawn: ArraySlice<SessionDisplayItem> { folded[undrawn...] }

    public mutating func drawEarlier() { tail.earlier(folded) }

    /// While the reader is at the end, a session open for long keeps no more than its latest rows.
    public mutating func trimDrawn() { tail.keep(folded, atEnd: true) }

    /// Reading a session again (the app returned, the socket reconnected) keeps the first drawn row.
    private mutating func fold() {
        folded = SessionDisplayItem.fold(items, open: openKey)
        tail.keep(folded, atEnd: false)
    }

    private mutating func clearItems() {
        items = []
        folded = []
        tail = ThreadTail()
    }

    public var openSession: SessionSummary? { openKey.flatMap { k in sessions.first { $0.key == k } } }

    /// Active since it was last opened here. The open one is being read.
    public func hasNews(_ s: SessionSummary) -> Bool { s.key != openKey && seen.isNew(s) }

    /// The uplink frame that states the current watch: `sessions_watch` while watching, else
    /// `sessions_unwatch`.
    public var watchFrame: [String: Any] {
        guard watching else { return ["type": "sessions_unwatch"] }
        return ["type": "sessions_watch", "open": openKey.map { $0 as Any } ?? NSNull()]
    }

    /// Opens the drawer; returns the frame to send, nil when nothing changed on the wire.
    public mutating func openDrawer() -> [String: Any]? {
        guard !drawerOpen, !pinned else { return nil }
        let was = watching
        // Watched already, the list is current and sorted.
        if !was { sortNext = true }
        drawerOpen = true
        return was ? nil : watchFrame
    }

    public mutating func closeDrawer() -> [String: Any]? {
        guard drawerOpen else { return nil }
        drawerOpen = false
        return watching ? nil : watchFrame
    }

    /// The layout shows the list all the time, or stops doing so. The open session stays open.
    public mutating func setPinned(_ on: Bool) -> [String: Any]? {
        guard on != pinned else { return nil }
        let was = watching
        if on, !was { sortNext = true }
        pinned = on
        if on { drawerOpen = false }
        return was == watching ? nil : watchFrame
    }

    /// Opens a session (the drawer closes over it).
    public mutating func open(_ key: String) -> [String: Any]? {
        drawerOpen = false
        guard key != openKey else { return nil }
        openKey = key
        if let s = openSession { seen.opened(s) }
        clearItems()
        loaded = false
        return watchFrame
    }

    /// Leaves the open session; back to the room thread. The last list and its error stay: opening
    /// the drawer again slides in a list already drawn, and the fresh one replaces it in place.
    public mutating func closeSession() -> [String: Any]? {
        guard openKey != nil else { return nil }
        openKey = nil
        clearItems()
        loaded = false
        return watchFrame
    }

    /// Back to the room thread from the drawer or a session: one change.
    public mutating func showRoom() -> [String: Any]? {
        guard drawerOpen || openKey != nil else { return nil }
        drawerOpen = false
        return closeSession() ?? (watching ? nil : watchFrame)
    }

    /// Pairing changed or the scope was lost: nothing of the old view stays, the list included.
    public mutating func reset() -> [String: Any]? {
        let frame = showRoom()
        sessions = []
        ordered = []
        listed = false
        error = nil
        seen = SeenSessions()
        notifyKey = nil
        notifyOutcome = nil
        return frame
    }

    /// Applies a downlink event; returns whether anything shown changed.
    public mutating func apply(_ event: SessionEvent) -> Bool {
        switch event {
        case .sessions(let list):
            guard watching else { return false }
            let changed = list != sessions || error != nil || !listed || sortNext
            sessions = list
            arrange()
            seen.listed(list, open: openKey)
            listed = true
            error = nil
            return changed
        case .error(let e):
            guard watching, error != e else { return false }
            error = e
            return true
        case .rows(let key, let rows, let initial, let gap):
            guard key == openKey else { return false }
            if initial {
                items = []
                loaded = true
            }
            if gap, !rows.isEmpty { items.append(.gap(id: rows[0].id)) }
            defer { fold() }
            for r in rows {
                // A row already shown is replaced in place (a tool step that failed later comes
                // again under its id).
                if let i = items.firstIndex(where: { if case .row(let o) = $0 { o.id == r.id } else { false } }) {
                    items[i] = .row(r)
                } else {
                    items.append(.row(r))
                }
            }
            error = nil
            return true
        case .notifyResult(let id, let reason):
            guard id == pendingNotify else { return false }
            pendingNotify = nil
            notifyOutcome = reason.map(NotifyOutcome.failed) ?? .sent
            return true
        }
    }
}

/// What the opened session's thread shows: rows as they are, except that consecutive tool rows
/// fold into one steps item, as a room turn's steps fold above its answer (duoduo's own tools
/// stand alone), and a notification that
/// says neither what nor from whom is left out (a finished job reports back without any text), as
/// is an answer without words or files. An answer carries how long its turn took.
public enum SessionDisplayItem: Identifiable, Equatable, Sendable {
    case gap(id: String)
    case row(SessionRow)
    /// Tool rows in order; the id is the first row's, so the item keeps it while steps are added.
    case steps(id: String, rows: [SessionRow])

    public var id: String {
        switch self {
        case .gap(let id): "gap:" + id
        case .row(let r): "row:" + r.id
        case .steps(let id, _): "steps:" + id
        }
    }

    /// `open` is the session shown: its own name as the sender says nothing.
    public static func fold(_ items: [SessionThreadItem], open: String? = nil) -> [SessionDisplayItem] {
        var out: [SessionDisplayItem] = []
        // The first rows may belong to a turn that began before them.
        var turn = TurnStart.unknown
        for item in items {
            if case .row(let r) = item { turn.next(r) } else { turn = .unknown }
            switch item {
            case .gap(let id):
                out.append(.gap(id: id))
            case .row(let r) where r.kind == .reply && r.files.isEmpty && r.text.map(isBlank) == true:
                continue
            case .row(let r) where r.to != nil:
                // Sent together with the skip that ends the turn, which answers first.
                if case .steps(_, let rows) = out.last, rows[0].skips {
                    out.insert(.row(r), at: out.count - 1)
                } else {
                    out.append(.row(r))
                }
            case .row(var r) where r.kind == .reply:
                r.took = turn.took
                out.append(.row(r))
            case .row(let r) where r.kind == .tool:
                if case .steps(let id, let rows) = out.last, r.ownTool == nil, rows[0].ownTool == nil {
                    out[out.count - 1] = .steps(id: id, rows: rows + [r])
                } else {
                    out.append(.steps(id: r.id, rows: [r]))
                }
            case .row(let r) where r.kind == .notify && r.preview == nil && r.note == nil && r.fromLabel == nil && (r.from == nil || r.from == open):
                continue
            case .row(let r):
                out.append(.row(r))
            }
        }
        return out
    }

    private static func isBlank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }

    /// Where the turn being read began: at the first input after the last turn ended.
    private enum TurnStart {
        case unknown
        case awaited
        case at(Date)
        case ended(TimeInterval?)

        var took: TimeInterval? { if case .ended(let t) = self { t } else { nil } }

        mutating func next(_ r: SessionRow) {
            if case .ended = self { self = .awaited }
            switch r.kind {
            // A command is answered by a receipt, which ends no turn, so it starts none.
            case .message where r.text?.hasPrefix("/") == true:
                break
            case .message, .notify:
                if case .awaited = self, let d = r.date { self = .at(d) }
            case .system where r.label == "start":
                if let d = r.date { self = .at(d) }
            case .system where r.label == "interrupted":
                self = .awaited
            case .tool where r.skips:
                self = .awaited
            case .reply where r.to == nil:
                if case .at(let from) = self, let d = r.date { self = .ended(d.timeIntervalSince(from)) } else { self = .ended(nil) }
            case .reply, .system, .tool:
                break
            }
        }
    }
}
