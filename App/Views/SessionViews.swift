// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import PocketCore
import SwiftUI

/// The session list (devices with the `sessions` scope): 多多 first, then the daemon's other
/// sessions and jobs in one list, the running ones first. A drawer, or beside the conversation on
/// the open foldable.
struct SessionDrawer: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var viewer: SessionViewer
    /// Set where the list is always on screen: it then carries settings and the Passport.
    var sheet: Binding<ConversationView.Sheet?>?
    /// Set with `sheet`: puts the list away.
    var onHide: (() -> Void)?

    var body: some View {
        let st = viewer.state
        VStack(alignment: .leading, spacing: 0) {
            if let sheet { header(sheet) }
            Button { viewer.showRoom() } label: { roomRow(selected: st.openKey == nil) }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            Divider().padding(.horizontal, 18)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if let e = st.error {
                        Text(e == .forbidden ? String(localized: "这台手机没有查看会话的权限")
                             : String(localized: "暂时读不到多多的会话，正在重试"))
                            .font(.footnote).foregroundStyle(Palette.attention)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                    } else if !st.listed {
                        ProgressView().frame(maxWidth: .infinity).padding(20)
                    } else if st.sessions.isEmpty {
                        Text(String(localized: "没有其他会话")).font(.footnote).foregroundStyle(Palette.secondary)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                    }
                    ForEach(st.ordered) { s in
                        Button { viewer.open(s.key) } label: {
                            DrawerRow(title: s.name, detail: [sourceName(s), toolText(s)].compactMap { $0 }.joined(separator: " · "),
                                      trailing: s.running ? String(localized: "正在运行") : s.lastEvent.map(activityText),
                                      selected: s.key == st.openKey, running: s.running, news: st.hasNews(s))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .animation(.snappy, value: st.ordered.map(\.key))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.cell.ignoresSafeArea())
    }

    private func header(_ sheet: Binding<ConversationView.Sheet?>) -> some View {
        HStack(spacing: 8) {
            if let onHide { ListButton(label: String(localized: "收起会话列表"), action: onHide) }
            Spacer(minLength: 0)
            if model.device.paired { Button { sheet.wrappedValue = .passport } label: { PassportChip() } }
            Button { sheet.wrappedValue = .settings } label: { Image(systemName: "gearshape").font(.body).frame(width: 44, height: 44) }
                .foregroundStyle(Palette.brand)
                .accessibilityLabel(String(localized: "设置"))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .frame(minHeight: RoomStrip.height)
    }

    /// 多多: what it is doing, else its last answer.
    private func roomRow(selected: Bool) -> some View {
        let p = model.presence
        let resting = p.live && p.mood == .idle
        let last = model.lastReply
        return DrawerRow(title: String(localized: "多多"),
                         detail: resting ? last.map { MarkdownDoc.plainText($0.text) } ?? model.settings.roomTitle : p.subtitle,
                         trailing: last?.at.map(activityText), selected: selected, running: false, news: viewer.roomNews)
    }
}

/// Puts the list away or brings it back, at the same place on screen both ways.
struct ListButton: View {
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "sidebar.left").font(.body).frame(width: 44, height: 44) }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.brand)
            .accessibilityLabel(label)
    }
}

private struct DrawerRow: View {
    var title: String
    var detail: String
    var trailing: String?
    var selected: Bool
    var running: Bool
    /// Active since it was last read here: the name is bold, and spoken as such.
    var news: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // The trailing words say it too.
            Circle().fill(running ? Palette.ok : .clear).frame(width: 7, height: 7).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.body.weight(news ? .bold : .regular)).foregroundStyle(Palette.text).lineLimit(1)
                        .accessibilityLabel(news ? Text(verbatim: title + String(localized: "，") + String(localized: "有新内容")) : Text(verbatim: title))
                    Spacer(minLength: 0)
                    if let trailing {
                        Text(trailing).font(.caption).foregroundStyle(running ? Palette.brand : Palette.secondary).lineLimit(1).fixedSize()
                    }
                }
                Text(detail).font(.footnote).foregroundStyle(Palette.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Palette.brandWash : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// 「正在用 Read」 while a tool runs.
func toolText(_ s: SessionSummary) -> String? { s.tool.map { String(localized: "正在用 \($0)") } }

extension AppModel {
    /// 多多's newest finished answer.
    var lastReply: ThreadRow.Duoduo? {
        for case .duoduo(let d) in chat.rows.reversed() where !d.text.isEmpty { return d }
        return nil
    }
}

/// Last activity: the time today, else the date.
private func activityText(_ d: Date) -> String {
    let c = Calendar.current
    return c.isDateInToday(d) ? hm(d) : c.isDateInYesterday(d) ? String(localized: "昨天") : d.formatted(.dateTime.month().day())
}

/// An opened session: its thread, then the input. Typing here notifies the session, and the input
/// looks different from the room's so the two are not confused.
struct SessionColumn: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var viewer: SessionViewer
    var onPullDown: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            // A new thread per session: it starts at its end, wherever the last one was left.
            SessionThreadView(viewer: viewer, onPullDown: onPullDown).id(viewer.state.openKey)
                .overlay(alignment: .bottom) { ToastSlot() }
            if let s = viewer.state.openSession {
                if model.notifyEnabled, s.notify {
                    // A new input per session: each starts from its own draft.
                    NotifyInput(viewer: viewer, session: s).id(s.key)
                } else {
                    Text(model.notifyEnabled ? NotifyFailure.notNotifiable.text : String(localized: "这台手机只能查看这个会话"))
                        .font(.footnote).foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
                }
            }
        }
    }
}

/// An opened session, read-only: its recent rows as the daemon holds them, then live rows.
struct SessionThreadView: View {
    @ObservedObject var viewer: SessionViewer
    /// The reader is at the end of the session (`TracksEnd`).
    @State private var atBottom = true
    /// Height of the visible area; the content is at least this tall, rows at its bottom
    /// (`ThreadView`).
    @State private var viewport: CGFloat = 0
    /// Half-folded on the table, pulling down past the top of the list closes the session.
    var onPullDown: (() -> Void)?
    private static let bottomID = "session-bottom"
    private static let readingWidth: CGFloat = 640
    /// Pulling the list down this far past its top closes the session. Display only, tuned by hand
    /// on the iPhone Duo simulator.
    static let pullToClose: CGFloat = 90

    var body: some View {
        let st = viewer.state
        ScrollViewReader { proxy in
            ScrollView {
                // Not lazy: `drawn` is bounded, and every row has its real height.
                VStack(spacing: 6) {
                    if st.error == .unavailable {
                        Text(String(localized: "暂时读不到多多的会话，正在重试"))
                            .font(.caption).foregroundStyle(Palette.attention).padding(8)
                    }
                    if !st.loaded {
                        ProgressView().padding(24)
                    } else if st.items.isEmpty {
                        Text(String(localized: "最近没有活动")).font(.subheadline).foregroundStyle(Palette.secondary).padding(24)
                    }
                    let drawn = st.drawn
                    if st.undrawn > 0 {
                        Button(String(localized: "更早的 \(st.undrawn) 条")) {
                            // The reader stays at the row that was first.
                            let first = drawn.first?.id
                            atBottom = false
                            viewer.drawEarlier()
                            DispatchQueue.main.async { proxy.scrollTo(first, anchor: .top) }
                        }
                        .font(.caption).foregroundStyle(Palette.brand).padding(8)
                    }
                    ForEach(drawn) { item in
                        SessionItemView(item: item, source: source(of: item, st)).id(item.id)
                            .transition(.opacity)
                    }
                    // Lazy for the marker alone: before iOS 18 it says where the reader is by
                    // appearing and disappearing.
                    LazyVStack(spacing: 0) {
                        Color.clear.frame(height: 1).modifier(EndMarker(atBottom: $atBottom))
                    }
                    .id(Self.bottomID)
                }
                // A readable column on a wide display (iPhone Duo's inner screen); the full width
                // on a phone.
                .frame(maxWidth: Self.readingWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: viewport, alignment: .bottom)
            }
            .defaultScrollAnchor(.bottom)
            .modifier(TracksEnd(atBottom: $atBottom))
            // A row that grows after layout moves the end, so follow it.
            .modifier(FollowsGrowth(following: atBottom) { proxy.scrollTo(Self.bottomID, anchor: .bottom) })
            .overlay(alignment: .bottomTrailing) {
                JumpToEnd(shown: !atBottom) {
                    // Not animated: rows that change on the way would leave the animation short of
                    // the end, and the reader counted as scrolled away.
                    atBottom = true
                    proxy.scrollTo(Self.bottomID, anchor: .bottom)
                }
            }
            .modifier(HidesKeyboard())
            .modifier(PullToClose(action: onPullDown))
            // A notification opened at the end grows upwards; its line is kept on screen.
            .environment(\.revealRow) { id in
                guard atBottom else { return }
                atBottom = false
                DispatchQueue.main.async { proxy.scrollTo(id, anchor: .top) }
            }
            // As in `ThreadView`: while the reader is at the end, every change scrolls to the end
            // row after layout.
            // A reader scrolled up stays where they are.
            .onChange(of: st.items) { _, _ in
                guard atBottom else { return }
                viewer.trimDrawn()
                DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                viewport = size.height
                guard atBottom else { return }
                DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
        }
    }

    /// Who sent a row, by its name in the list; nothing when the session sent it to itself.
    /// Resolved here so a row holds only its own text, and a list refresh does not rebuild it.
    private func source(of item: SessionDisplayItem, _ st: SessionViewerState) -> String? {
        guard case .row(let r) = item, r.kind == .message || r.kind == .notify else { return nil }
        guard let key = r.from, key != st.openKey else { return nil }
        if let s = st.sessions.first(where: { $0.key == key }) { return s.name }
        // Not listed: the readable part of the key (`job:<name>.<hash>`, `<source>:<name>:…`).
        if key.hasPrefix("job:") {
            let id = key.dropFirst("job:".count)
            return id.lastIndex(of: ".").map { String(id[..<$0]) } ?? String(id)
        }
        let parts = key.split(separator: ":")
        return parts.count > 1 ? String(parts[1]) : key
    }
}

/// Calls `action` when the list is pulled down past its top by `SessionThreadView.pullToClose`.
private struct PullToClose: ViewModifier {
    var action: (() -> Void)?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let action {
            content.onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y + g.contentInsets.top < -SessionThreadView.pullToClose
            } action: { _, past in
                if past { withAnimation(.smooth(duration: 0.4)) { action() } }
            }
        } else {
            content
        }
    }
}

private struct SessionItemView: View {
    let item: SessionDisplayItem
    /// The sending session's name, for a message or a notification from elsewhere.
    let source: String?

    var body: some View {
        switch item {
        case .gap:
            Text(String(localized: "中间省略了一些记录"))
                .font(.caption2).foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        case .steps(_, let rows):
            SessionSteps(rows: rows)
        case .row(let r):
            switch r.kind {
            case .message:
                if let name = r.fromLabel {
                    MemberBubble(name: name, row: r)
                } else if r.preview != nil || r.note != nil {
                    VStack(alignment: .trailing, spacing: 0) {
                        MineBubble(text: r.text ?? "", quote: r.quote, voiceSource: nil, durationMs: nil, attachments: [],
                                   meta: source.map { .plain(String(localized: "来自「\($0)」")) }, dimmed: false)
                        if let n = r.note { AgentNote(text: n).padding(.horizontal, 6).padding(.leading, 56) }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            case .reply:
                ReplyBubble(row: r)
            case .notify where r.note != nil && r.fromLabel != nil:
                // A forwarded chat message: a person's words, not a report.
                MemberBubble(name: r.fromLabel ?? "", row: r)
            case .notify:
                NotifyLine(id: item.id, row: r, from: r.fromLabel ?? source)
            case .tool:
                SessionSteps(rows: [r])
            case .system:
                Text(r.text ?? "")
                    .font(.caption2).foregroundStyle(Palette.tertiary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
            }
        }
    }
}

/// A notification that entered the session, from another session or a device. It is written for the
/// agent, so it is one line, like the steps: a bell, who sent it and how it starts. A tap opens the
/// whole text.
private struct NotifyLine: View {
    let id: String
    let row: SessionRow
    let from: String?
    @State private var open = false
    @Environment(\.revealRow) private var reveal

    var body: some View {
        let preview = row.preview
        let opens = preview != nil || row.note != nil
        VStack(alignment: .leading, spacing: 6) {
            Button {
                open.toggle()
                if open { reveal?(id) }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "bell.fill").font(.caption2).accessibilityHidden(true)
                    Text(verbatim: [from ?? String(localized: "通知"), preview ?? String(localized: "没有正文")].joined(separator: " · "))
                        .lineLimit(1).truncationMode(.tail)
                        .accessibilityLabel(from.map { String(localized: "通知 · 来自「\($0)」") } ?? String(localized: "通知"))
                        .accessibilityValue(preview ?? String(localized: "没有正文"))
                    if opens {
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(open ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    Spacer(minLength: 4)
                    if let at = row.date { Text(hm(at)).monospacedDigit() }
                }
                .font(.caption)
                .foregroundStyle(Palette.notice)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(FoldLineStyle())
            .disabled(!opens)
            .accessibilityHint(!opens ? "" : open ? String(localized: "收起") : String(localized: "展开"))
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    if let q = row.quote { AnsweredLine(text: q) }
                    if let t = row.text, !t.isEmpty {
                        Text(t).font(.subheadline).foregroundStyle(Palette.text).textSelection(.enabled)
                    }
                    if let n = row.note { AgentNote(text: n) }
                }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.notice.opacity(0.45)))
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What someone wrote in the session's group chat: on the left under their name, as chat apps show
/// it, on a lighter fill than the session's own answers.
private struct MemberBubble: View {
    let name: String
    let row: SessionRow

    var body: some View {
        let text = row.text ?? ""
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(name).lineLimit(1)
                if let at = row.date { Text(hm(at)).monospacedDigit() }
            }
            .font(.caption).foregroundStyle(Palette.secondary).padding(.horizontal, 6)
            if row.quote != nil || !text.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let q = row.quote { AnsweredLine(text: q) }
                    if !text.isEmpty {
                        Text(linkified(text)).font(.body).foregroundStyle(Palette.text).tint(Palette.brand).textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(BubbleShape(mine: false, tail: true).fill(Palette.cell))
                .overlay(BubbleShape(mine: false, tail: true).stroke(Palette.hairline))
                .contextMenu {
                    Button { UIPasteboard.general.string = text.isEmpty ? row.quote : text } label: { Label(String(localized: "拷贝"), systemImage: "doc.on.doc") }
                }
            }
            if let n = row.note { AgentNote(text: n).padding(.horizontal, 6) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 56)
    }
}

/// The message being answered: one line behind a bar; a tap shows all of it.
private struct AnsweredLine: View {
    let text: String
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Text(open ? text : MarkdownDoc.plainText(text).replacing("\n", with: " "))
                .font(.footnote).foregroundStyle(Palette.secondary)
                .lineLimit(open ? nil : 1).multilineTextAlignment(.leading)
                .padding(.leading, 9)
                .overlay(alignment: .leading) { Capsule().fill(Palette.placeholder).frame(width: 2.5) }
                .contentShape(Rectangle())
        }
        .buttonStyle(FoldLineStyle())
        .accessibilityLabel(String(localized: "引用：\(text)"))
    }
}

/// What the channel added for the agent: folded, since it is not for people.
private struct AgentNote: View {
    let text: String
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { open.toggle() } label: {
                HStack(spacing: 5) {
                    Text(String(localized: "给 agent 的说明"))
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).rotationEffect(.degrees(open ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .font(.caption).foregroundStyle(Palette.tertiary)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(FoldLineStyle())
            .accessibilityHint(open ? String(localized: "收起") : String(localized: "展开"))
            if open { Text(text).font(.footnote).foregroundStyle(Palette.secondary).textSelection(.enabled) }
        }
    }
}

/// Where a session lives: 飞书, 房间; 任务 for a job.
func sourceName(_ s: SessionSummary) -> String? {
    switch s.source {
    case .feishu: String(localized: "飞书")
    case .room: String(localized: "房间")
    case .job: String(localized: "任务")
    case .other(let prefix): prefix.isEmpty ? nil : prefix
    }
}

/// The input of a session that takes notifications, always there like the room's, in the notice
/// colour with a bell: sending puts a notification into that session. Text only. The draft is
/// kept per session and cleared once delivered; a refusal shows above it and keeps the text.
private struct NotifyInput: View {
    @ObservedObject var viewer: SessionViewer
    let session: SessionSummary
    @State private var text: String
    @FocusState private var focused: Bool

    init(viewer: SessionViewer, session: SessionSummary) {
        self.viewer = viewer
        self.session = session
        _text = State(initialValue: viewer.drafts[session.key] ?? "")
    }

    var body: some View {
        let st = viewer.state
        let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .leading, spacing: 6) {
            if st.notifyKey == session.key, case .failed(let reason) = st.notifyOutcome {
                Text(reason.text).font(.footnote).foregroundStyle(Palette.attention).padding(.horizontal, 4)
            }
            HStack(alignment: .bottom, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "bell").foregroundStyle(Palette.notice).accessibilityHidden(true)
                    TextField(String(localized: "通知 \(session.name)…"), text: $text,
                              prompt: Text(String(localized: "通知 \(session.name)…")).foregroundStyle(Palette.notice), axis: .vertical)
                        .lineLimit(1...6)
                        .focused($focused)
                        .accessibilityHint(String(localized: "多多会在那个会话里处理这条通知"))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 38)
                .background(RoundedRectangle(cornerRadius: 19, style: .continuous).fill(Palette.cell))
                .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(Palette.notice, lineWidth: 1))
                .contentShape(Rectangle())
                .onTapGesture { focused = true }

                if st.pendingNotify != nil {
                    ProgressView().frame(width: 38, height: 38)
                } else if !empty {
                    Button { viewer.notify() } label: { Image(systemName: "arrow.up") }
                        .buttonStyle(CircleButtonStyle(fill: Palette.notice, fg: Palette.background, size: 38))
                        .accessibilityLabel(String(localized: "发送通知"))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(Palette.background)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
        .onChange(of: text) { _, t in viewer.setDraft(t, for: session.key) }
        .onChange(of: st.notifyOutcome) { _, o in if o == .sent { text = viewer.drafts[session.key] ?? "" } }
    }
}

private extension NotifyFailure {
    var text: String {
        switch self {
        case .forbidden: String(localized: "这台设备没有发通知的权限，需要重新配对")
        case .notNotifiable: String(localized: "这个会话不接收通知")
        case .notFound: String(localized: "多多那边已经没有这个会话了")
        case .failed: String(localized: "没有送到，请稍后再试")
        }
    }
}

/// Consecutive tool steps folded into one line that says what was done, 「运行 4 条命令，读 2 个文件
/// · 1 个失败」; the chevron opens every step. The session saw a failure and went on, so the line
/// only counts it; the list says why. A single step is its own line, with its error under it.
private struct SessionSteps: View {
    let rows: [SessionRow]
    @State private var open = false

    var body: some View {
        let single = rows.count == 1 ? rows[0] : nil
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: single.map(icon) ?? "command").font(.caption2)
                    Text(single.map(line) ?? summary)
                        .lineLimit(1).truncationMode(.tail)
                    if rows.count > 1 {
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                }
                .font(.caption)
                .foregroundStyle(single?.failed == true ? Palette.attention : Palette.tertiary)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(FoldLineStyle())
            .disabled(rows.count == 1)
            if let e = single?.error { why(e) }
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rows) { r in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: icon(r)).font(.caption2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line(r))
                                if let e = r.error { why(e) }
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(r.failed ? Palette.attention : Palette.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.theirsFill.opacity(0.6)))
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func why(_ error: String) -> some View {
        Text(error).font(.caption).foregroundStyle(Palette.secondary).lineLimit(2)
    }

    private func icon(_ r: SessionRow) -> String {
        if r.failed { return "exclamationmark.triangle" }
        return switch r.ownTool {
        case "Notify": "bell"
        case "RemindDuoduo": "alarm"
        case "ManageJob": "calendar"
        case "QueueOutboundAttachment": "paperclip"
        case "Skip": "moon.zzz"
        default: "command"
        }
    }

    private func line(_ r: SessionRow) -> String {
        guard r.skips else { return r.toolLine }
        return [String(localized: "没有回复"), r.inputSummary].compactMap { $0 }.joined(separator: " · ")
    }

    private var summary: String {
        let parts = SessionRow.tally(rows).map { work, n in
            switch work {
            case .command: String(localized: "运行 \(n) 条命令")
            case .read: String(localized: "读 \(n) 个文件")
            case .edit: String(localized: "改 \(n) 个文件")
            case .search: String(localized: "搜索 \(n) 次")
            case .other: String(localized: "其他 \(n) 步")
            }
        }
        let failed = rows.count(where: \.failed)
        return parts.joined(separator: String(localized: "，")) + (failed > 0 ? " · " + String(localized: "\(failed) 个失败") : "")
    }
}

/// A session's answer: Markdown like 多多's room answers, without the room's reply and read-aloud
/// actions (the viewer is read-only). A message it sent into a chat says which one above it.
private struct ReplyBubble: View {
    let row: SessionRow
    @State private var sharing: SharedText?

    var body: some View {
        let text = row.text ?? ""
        VStack(alignment: .leading, spacing: 4) {
            if let to = row.to {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.turn.up.right").font(.caption2).accessibilityHidden(true)
                    Text(to.isEmpty ? String(localized: "发到群聊") : String(localized: "发到 \(to)")).lineLimit(1)
                }
                .font(.caption).foregroundStyle(Palette.secondary).padding(.horizontal, 6)
            }
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                MarkdownView(text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(BubbleShape(mine: false, tail: true).fill(Palette.theirsFill))
                    .contextMenu {
                        Button { UIPasteboard.general.string = text } label: { Label(String(localized: "拷贝"), systemImage: "doc.on.doc") }
                        ShareTextActions(text: text) { sharing = SharedText(blocks: MarkdownDoc.parse(text)) }
                    }
                    .sheet(item: $sharing) { ShareTextSheet(shared: $0) }
            }
            ForEach(Array(row.files.enumerated()), id: \.offset) { _, name in
                Label(name, systemImage: "paperclip").font(.footnote).foregroundStyle(Palette.secondary)
                    .lineLimit(1).truncationMode(.middle).padding(.horizontal, 6)
            }
            if let at = row.date {
                Text([hm(at), took].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(Palette.secondary).padding(.horizontal, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 56)
    }

    /// How long the turn took; an answer within the second says nothing.
    private var took: String? {
        guard let t = row.took, t >= 1 else { return nil }
        return String(localized: "用时 \(Duration.seconds(Int(t)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow)))")
    }
}
