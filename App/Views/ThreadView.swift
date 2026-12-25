// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import PocketCore
import SwiftUI

struct ThreadView: View {
    @EnvironmentObject var model: AppModel
    /// The reader is at the end of the thread (`TracksEnd`).
    @State private var atBottom = true
    /// Height of the visible area. The content is at least this tall, rows at its bottom, so the
    /// scroll offset never goes negative: with a negative offset (short thread under a bottom
    /// anchor) a scroll to the end row moved the rows a second screen down, off screen.
    @State private var viewport: CGFloat = 0
    /// Height of the rows laid out.
    @State private var drawnHeight: CGFloat = 0
    @State private var tail = ThreadTail()
    private static let bottomID = "thread-bottom"

    var body: some View {
        let rows = model.chat.rows
        let drawn = rows[tail.start(in: rows)...]
        ScrollViewReader { proxy in
            ScrollView {
                // Not lazy: with estimated heights a scroll to the end landed past the rows and the
                // whole thread was blank. `drawn` is bounded, and every row has its real height.
                VStack(spacing: 6) {
                    // The try-it room has no earlier days on the server, only in its cache.
                    if drawn.count < rows.count || !model.trying || model.chat.hasEarlierCached {
                        OlderHeader(first: drawn.first?.id) {
                            // Rows this phone has come before a day it must ask for.
                            guard drawn.count < rows.count else { return ConversationStore.shared.loadOlder() }
                            // At the top of more than a screen the reader left the end, also when a
                            // tap on the status bar took them there, which is no scroll phase.
                            if drawnHeight > viewport { atBottom = false }
                            tail.earlier(rows)
                        }
                    }
                    ForEach(drawn) { row in
                        RowView(row: row).id(row.id)
                    }
                    // Lazy for the marker alone: before iOS 18 it says where the reader is by
                    // appearing and disappearing.
                    LazyVStack(spacing: 0) {
                        Color.clear.frame(height: 1).modifier(EndMarker(atBottom: $atBottom))
                    }
                    .id(Self.bottomID)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { drawnHeight = $0 }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: viewport, alignment: .bottom)
            }
            .defaultScrollAnchor(.bottom)
            .modifier(TracksEnd(atBottom: $atBottom))
            .modifier(FollowsGrowth(following: atBottom) { proxy.scrollTo(Self.bottomID, anchor: .bottom) })
            .overlay(alignment: .bottomTrailing) {
                JumpToEnd(shown: !atBottom) {
                    // Not animated: rows that change on the way would leave the animation short of
                    // the end, and the reader counted as scrolled away.
                    atBottom = true
                    proxy.scrollTo(Self.bottomID, anchor: .bottom)
                }
            }
            .environment(\.replyTarget, model)
            .modifier(HidesKeyboard())
            // The rows before the reader's place grew: the row that was first stays at the top.
            .onChange(of: drawn.first?.id) { first, _ in
                guard !atBottom, let first else { return }
                proxy.scrollTo(first, anchor: .top)
            }
            // The bottom anchor alone is not enough when a row changes height. While the reader is
            // at the end, every change scrolls to the end row after layout.
            .onChange(of: rows, initial: true) { _, rows in
                tail.keep(rows, atEnd: atBottom)
                guard atBottom else { return }
                DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
            // A send of one's own always lands at the end, and so does coming back from the ambient
            // call view: while it covered the thread, the end row counted as scrolled away.
            .onChange(of: model.sentCount) { _, _ in follow(proxy) }
            .onChange(of: model.ambientExpanded) { _, open in if !open { follow(proxy) } }
            // The same when the viewport changes: its height (the ambient bar or a banner comes
            // or goes, the composer grows) or its width (the list beside it, the fold).
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                viewport = size.height
                guard atBottom else { return }
                DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
            // The bottom anchor keeps the newest row in view, so a row that grows pushes its own
            // top upwards; an opened step list is brought back to the top of the screen.
            .environment(\.revealRow) { id in
                atBottom = false
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .top) }
            }
        }
    }
}

extension ThreadView {
    fileprivate func follow(_ proxy: ScrollViewProxy) {
        atBottom = true
        DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
    }
}

private struct RevealRowKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    /// Scrolls the thread so the row with this id starts at the top.
    var revealRow: ((String) -> Void)? {
        get { self[RevealRowKey.self] }
        set { self[RevealRowKey.self] = newValue }
    }
}

/// Top of the thread: while it is on screen it asks for earlier rows, first the ones this phone
/// holds, then the room log backwards one day at a time (design §8).
struct OlderHeader: View {
    @EnvironmentObject var model: AppModel
    /// The first row drawn. Once it changed, a header still on screen asks again.
    var first: String?
    var earlier: () -> Void
    @State private var visible = false

    var body: some View {
        Group {
            switch model.chat.older {
            case .loading:
                ProgressView().padding(8)
            case .exhausted(let before):
                Button(String(localized: "\(before) 之前 \(ConversationStore.historyScanDays) 天没有记录 · 继续找")) {
                    ConversationStore.shared.loadOlder()
                }
                .font(.caption)
                .foregroundStyle(Palette.tertiary)
                .padding(8)
            case .idle:
                Color.clear.frame(height: 1)
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Bool.self) { g in
            guard let shown = g.bounds(of: .scrollView) else { return false }
            return shown.intersects(CGRect(origin: .zero, size: g.size))
        } action: { visible = $0 }
        .onChange(of: Ask(visible: visible, first: first, oldest: model.chat.rows.first?.id, idle: model.chat.older == .idle, more: more)) { _, ask in
            if ask.visible, ask.idle, ask.more { earlier() }
        }
    }
}

extension OlderHeader {
    private struct Ask: Equatable {
        var visible: Bool
        var first: String?
        var oldest: String?
        var idle: Bool
        var more: Bool
    }

    private var more: Bool {
        first != model.chat.rows.first?.id || model.chat.hasEarlierCached
            || (model.chat.connection == .online && model.chat.hasHistory)
    }
}

struct RowView: View {
    let row: ThreadRow

    var body: some View {
        switch row {
        case .separator(_, let label):
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
        case .mine(let m):
            MineBubble(text: m.text, voiceSource: m.voiceSource, durationMs: m.durationMs, attachments: m.attachments,
                       meta: m.delivery.map { .plain($0) }, dimmed: false)
        case .duoduo(let d):
            DuoduoBubble(rowID: row.id, text: d.text, at: d.at, spoken: d.spoken, showTime: d.showTime, trace: d.trace,
                         attachments: d.attachments, question: d.question, pictures: d.pictures)
        case .folded(let f):
            FoldedNote(folded: f)
        case .heard(let h):
            HeardFold(heard: h)
        case .pending(let p):
            PendingRow(item: p)
        case .working(let w):
            WorkingBubble(working: w)
        case .provisional(let p, _):
            DuoduoBubble(rowID: row.id, text: p.text, at: p.at, spoken: nil, showTime: true, trace: p.trace)
        }
    }
}

// MARK: bubbles

enum Meta: Equatable {
    case plain(String)
    case attention(String)
    case progress(String)
}

struct MineBubble: View {
    var text: String
    /// What it answers, when that is not inside `text`.
    var quote: String?
    var voiceSource: String?
    var durationMs: Int?
    var attachments: [ChannelAttachment]
    var meta: Meta?
    var dimmed: Bool
    var failed = false
    @State private var sharing: SharedText?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            ForEach(attachments, id: \.self) { a in
                AttachmentView(attachment: a, mine: true)
            }
            if !text.isEmpty || quote != nil || voiceSource != nil {
                HStack(spacing: 8) {
                    if failed {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Palette.attention)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        if let voiceSource {
                            HStack(spacing: 4) {
                                Image(systemName: voiceSource == "passport" ? "candybarphone" : "mic.fill")
                                Text(voiceHead(voiceSource))
                            }
                            .font(.caption)
                            .opacity(0.75)
                        }
                        if text.isEmpty, voiceSource != nil {
                            VoiceGlyph().frame(width: 96, height: 16)
                        }
                        let parts = UserQuote.split(text)
                        if let q = quote ?? parts.quote {
                            QuoteLine(text: q)
                        }
                        if !parts.text.isEmpty {
                            Text(linkified(parts.text))
                                .font(.body)
                                .tint(Palette.mineText)
                                .textSelection(.enabled)
                        }
                    }
                    .foregroundStyle(Palette.mineText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(BubbleShape(mine: true, tail: true).fill(Palette.mineFill))
                    .opacity(dimmed ? 0.6 : 1)
                    .contextMenu {
                        Button { UIPasteboard.general.string = text.isEmpty ? quote ?? "" : text } label: { Label(String(localized: "拷贝"), systemImage: "doc.on.doc") }
                        let own = UserQuote.split(text).text
                        if !own.isEmpty {
                            ShareTextActions(text: own) { sharing = SharedText(blocks: [.paragraph(AttributedString(own))]) }
                        }
                    }
                    .sheet(item: $sharing) { ShareTextSheet(shared: $0) }
                }
            }
            if let meta { MetaLine(meta: meta) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 56)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11yLabel)
    }

    private func voiceHead(_ src: String) -> String {
        let name = src == "passport" ? "Passport" : String(localized: "语音")
        return durationMs.map { "\(name) · \(durationText($0))" } ?? name
    }

    private var a11yLabel: String {
        var parts = [String(localized: "我")]
        if let v = voiceSource { parts.append(v == "passport" ? String(localized: "Passport 语音") : String(localized: "语音")) }
        if let d = durationMs { parts.append(String(localized: "\(Int((Double(d) / 1000).rounded())) 秒")) }
        if !attachments.isEmpty { parts.append(String(localized: "\(attachments.count) 个附件")) }
        if let quote { parts.append(String(localized: "引用：\(quote)")) }
        parts.append(text)
        if case .attention(let s) = meta { parts.append(s) }
        return parts.joined(separator: String(localized: "，"))
    }
}

struct MetaLine: View {
    var meta: Meta
    var body: some View {
        HStack(spacing: 4) {
            switch meta {
            case .plain(let s): Text(s).foregroundStyle(Palette.tertiary)
            case .attention(let s):
                Image(systemName: "exclamationmark.circle.fill")
                Text(s)
            case .progress(let s):
                ProgressView().controlSize(.mini)
                Text(s).foregroundStyle(Palette.tertiary)
            }
        }
        .font(.caption2)
        .foregroundStyle(Palette.attention)
        .padding(.horizontal, 4)
    }
}

struct DuoduoBubble: View {
    /// The model for 回复, read without observing it: a bubble redraws (and parses its Markdown)
    /// only when its own text changes, not on every publish of the model.
    @Environment(\.replyTarget) private var replyTarget
    var rowID: String
    var text: String
    var at: Date?
    var spoken: String?
    var showTime: Bool
    var trace: TurnState.Trace
    /// Files 多多 sent: images inline (tap to view), other files as cards (Quick Look).
    var attachments: [ChannelAttachment] = []
    /// The user's message this answers, for 分享为图片.
    var question: String?
    /// The images of this answer, for 分享为图片.
    var pictures: [ChannelAttachment] = []
    @State private var sharing: SharedText?

    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Outside the bubble: the bubble's long-press menu must not sit over the toggle.
            if !trace.steps.isEmpty {
                TraceStrip(trace: trace, rowID: rowID)
            }
            ForEach(attachments, id: \.self) { a in
                AttachmentView(attachment: a, mine: false)
            }
            if hasText {
                MarkdownView(text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(BubbleShape(mine: false, tail: true).fill(Palette.theirsFill))
                    .contextMenu {
                        Button {
                            replyTarget?.voiceInput = false
                            replyTarget?.quote = text
                        } label: { Label(String(localized: "回复"), systemImage: "arrowshape.turn.up.left") }
                        // Reads the text this bubble shows; the channel strips its markdown.
                        Button { AmbientController.shared.readAloud(text) } label: {
                            Label(String(localized: "朗读"), systemImage: "speaker.wave.2")
                        }
                        Button { UIPasteboard.general.string = text } label: { Label(String(localized: "拷贝"), systemImage: "doc.on.doc") }
                        ShareTextActions(text: text) {
                            sharing = SharedText(blocks: MarkdownDoc.parse(text), question: question, pictures: pictures)
                        }
                    }
                    .sheet(item: $sharing) { ShareTextSheet(shared: $0) }
            }
            if showTime, at != nil || spoken != nil {
                HStack(spacing: 6) {
                    if let at { Text(hm(at)) }
                    if let spoken { Text("· " + spoken) }
                }
                .font(.caption2)
                .foregroundStyle(Palette.tertiary)
                .padding(.horizontal, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 56)
        // The step toggle and files stay their own elements so VoiceOver can open them.
        .accessibilityElement(children: attachments.isEmpty && trace.steps.isEmpty ? .combine : .contain)
        .accessibilityLabel(String(localized: "多多\(at.map { String(localized: "，") + hm($0) } ?? "")\(attachments.isEmpty ? "" : String(localized: "，发来 \(attachments.count) 个附件"))：\(text)"))
    }
}

/// Text DuoDuo wrote and did not say: one muted line, like the steps line; the chevron opens the
/// text. It is not a reply, so it never looks like a bubble.
struct FoldedNote: View {
    let folded: ThreadRow.Folded
    @State private var open = false
    @Environment(\.revealRow) private var reveal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: toggle) {
                HStack(spacing: 5) {
                    Text(String(localized: "没说出口的话"))
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .font(.caption)
                .foregroundStyle(Palette.tertiary)
                .padding(.horizontal, 6)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(FoldLineStyle())
            .accessibilityHint(open ? String(localized: "收起") : String(localized: "展开"))
            if open {
                MarkdownView(folded.text, color: Palette.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.theirsFill.opacity(0.6)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 56)
    }

    private func toggle() {
        open.toggle()
        if open { reveal?(folded.id) }
    }
}

/// Overheard room speech, compact (decision Q6).
struct HeardFold: View {
    let heard: ThreadRow.Heard
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !heard.folded.isEmpty {
                Button { withAnimation(.easeInOut(duration: 0.2)) { open.toggle() } } label: {
                    HStack(spacing: 4) {
                        Text(open ? String(localized: "收起") : String(localized: "房间里还说了 \(heard.folded.count) 句"))
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption)
                    .foregroundStyle(Palette.tertiary)
                }
                .buttonStyle(.plain)
                if open { ForEach(Array(heard.folded.enumerated()), id: \.offset) { _, l in line(l) } }
            }
            ForEach(Array(heard.lines.enumerated()), id: \.offset) { _, l in line(l) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    @ViewBuilder private func line(_ l: ThreadRow.Heard.Line) -> some View {
        HStack(alignment: .center, spacing: 6) {
            if let s = l.speaker {
                Text(s)
                    .font(.caption2.weight(.semibold).monospaced())
                    .foregroundStyle(Palette.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .overlay(Capsule().stroke(Palette.hairline))
            } else {
                Image(systemName: "ear").font(.caption2).foregroundStyle(Palette.tertiary)
            }
            Text(l.text).font(.footnote).foregroundStyle(Palette.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(localized: "房间里\(l.speaker.map { " \($0) " } ?? "")：\(l.text)"))
    }
}

struct PendingRow: View {
    let item: OutboxItem

    var body: some View {
        let text: String
        var voice: String?
        var duration: Int?
        var atts: [ChannelAttachment] = []
        switch item.body {
        case .text(let t, let a):
            text = t
            atts = a
        case .voice(_, let ms):
            voice = "phone"
            duration = ms
            // Only the text the brain receives, once the channel reports it.
            if case .accepted(_, let cleaned) = item.state { text = cleaned ?? "" } else { text = "" }
        }
        let meta: Meta
        var dimmed = false
        switch item.state {
        case .queued:
            meta = .plain(String(localized: "等待连接，连上后发送"))
            dimmed = true
        case .sending:
            meta = .progress(item.isVoice ? String(localized: "正在识别…") : String(localized: "发送中"))
            dimmed = true
        case .failed(let reason):
            meta = .attention(reason)
        case .accepted(_, let cleaned):
            meta = item.isVoice && cleaned == nil ? .progress(String(localized: "正在识别…")) : .plain(String(localized: "已送达"))
        }
        var failed = false
        if case .failed = item.state { failed = true }
        return MineBubble(text: text, voiceSource: voice, durationMs: duration, attachments: atts, meta: meta, dimmed: dimmed,
                          failed: failed)
            .onTapGesture {
                if case .failed = item.state { ConversationStore.shared.retry(item.id) }
            }
            .contextMenu {
                if case .failed = item.state {
                    Button { ConversationStore.shared.retry(item.id) } label: { Label(String(localized: "重试"), systemImage: "arrow.clockwise") }
                }
                if !item.isAccepted {
                    Button(role: .destructive) { ConversationStore.shared.delete(item.id) } label: {
                        Label(String(localized: "删除"), systemImage: "trash")
                    }
                }
            }
            .accessibilityAction(named: String(localized: "重试")) {
                // Only a failed item: retry re-queues, so a sent one would go out twice.
                if case .failed = item.state { ConversationStore.shared.retry(item.id) }
            }
    }
}

/// The tool steps of an answered turn, like the Feishu channel's finished process card: one line
/// above the answer, 「任务已完成 · N 步 · T」; the chevron opens every step. The list is the whole
/// trace, uncapped like the Feishu channel's archive; the thread itself scrolls.
struct TraceStrip: View {
    let trace: TurnState.Trace
    let rowID: String
    @State private var open = false
    @Environment(\.revealRow) private var reveal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: toggle) {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle")
                    Text(trace.summaryLine).lineLimit(2)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .font(.caption)
                .foregroundStyle(Palette.tertiary)
                .padding(.horizontal, 6)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(FoldLineStyle())
            .accessibilityLabel(trace.summaryLine)
            .accessibilityHint(open ? String(localized: "收起执行过程") : String(localized: "展开执行过程"))
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "执行工具")).font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary)
                    ForEach(Array(trace.steps.enumerated()), id: \.offset) { _, s in
                        StepLine(step: s, current: false)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.theirsFill.opacity(0.6)))
                .accessibilityElement(children: .combine)
            }
        }
        #if DEBUG
        .task { if Demo.screen == "chat-done-tap" { try? await Task.sleep(nanoseconds: 1_000_000_000); toggle() } }
        #endif
    }

    private func toggle() {
        open.toggle()
        if open { reveal?(rowID) }
    }
}

/// One tool step: ⌘ glyph (the Feishu channel's tool icon) or a spinner while it runs, then
/// 「<name> <summary>」.
struct StepLine: View {
    let step: TurnState.Step
    let current: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            if current, !step.done {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: "command").font(.caption2).foregroundStyle(Palette.tertiary)
            }
            // Live: one line, so the working card keeps its height. In the opened list the line
            // may wrap; it is already cut to `ToolLine.maxChars`.
            Text(step.line)
                .foregroundStyle(current ? Palette.text : Palette.secondary)
                .lineLimit(current ? 1 : nil)
                .truncationMode(.tail)
        }
        .font(current ? .footnote : .caption)
    }
}

/// 多多 working (design §4.4): sits where the answer will appear. While tools run the card stays
/// bounded, like the Feishu channel's collapsed panel: the phase, the current step, and the
/// earlier steps folded into 「+N 步」. Two rows at most, each one line.
struct WorkingBubble: View {
    let working: TurnState.Working
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ThinkingDots(animate: !reduceMotion)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.brand)
                if working.foldedSteps > 0 {
                    Spacer(minLength: 8)
                    Text(String(localized: "+\(working.foldedSteps) 步"))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.tertiary)
                }
            }
            if let s = working.steps.last {
                StepLine(step: s, current: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: working.steps.isEmpty ? nil : .infinity, alignment: .leading)
        .background(BubbleShape(mine: false, tail: true).fill(Palette.theirsFill))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 56)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let s = working.steps.last else { return String(localized: "多多\(title)") }
        return String(localized: "多多\(title)，第 \(working.steps.count) 步：\(s.line)")
    }

    private var title: String {
        switch working.phase {
        case .received: String(localized: "收到了")
        case .thinking: String(localized: "在想")
        case .tool: String(localized: "在查")
        }
    }
}

struct ThinkingDots: View {
    var animate: Bool
    @Environment(\.scenePhase) private var scene
    @Environment(\.offstage) private var offstage
    var body: some View {
        // Paused off screen too: ambient keeps the app running behind the lock screen, and the
        // foldable's pane keeps levels built beside the one shown.
        TimelineView(.animation(minimumInterval: 0.25, paused: !animate || scene != .active || offstage)) { ctx in
            let step = animate ? Int(ctx.date.timeIntervalSinceReferenceDate * 4) % 3 : 2
            HStack(spacing: 3) {
                ForEach(0..<3) { i in
                    Circle()
                        .fill(Palette.brand)
                        .frame(width: 6, height: 6)
                        .opacity(i <= step ? 1 : 0.35)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Links and phone numbers become tappable (design §4.3); no markdown (decision Q10).
private let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue
    | NSTextCheckingResult.CheckingType.phoneNumber.rawValue)

func linkified(_ s: String) -> AttributedString {
    var a = AttributedString(s)
    guard let det = linkDetector else { return a }
    let ns = s as NSString
    for m in det.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
        guard let r = Range(m.range, in: s), let ar = Range(r, in: a) else { continue }
        if let url = m.url {
            a[ar].link = url
        } else if let phone = m.phoneNumber, let url = URL(string: "tel:" + phone.filter { "0123456789+".contains($0) }) {
            a[ar].link = url
        }
        a[ar].underlineStyle = .single
    }
    return a
}

/// Decorative bars for a voice note without a transcript yet.
struct VoiceGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let heights: [CGFloat] = [0.3, 0.6, 0.9, 0.5, 0.75, 1, 0.55, 0.35, 0.7, 0.9, 0.45, 0.6, 0.3, 0.8, 0.5, 0.35]
            let w = size.width / CGFloat(heights.count)
            for (i, h) in heights.enumerated() {
                let bh = max(2, h * size.height)
                ctx.fill(Path(roundedRect: CGRect(x: CGFloat(i) * w + w * 0.3, y: (size.height - bh) / 2, width: w * 0.4, height: bh),
                              cornerRadius: w * 0.2), with: .foreground)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The DuoDuo message a typed reply quotes, inside the user's own bubble: a bar and a few lines.
/// The full quote was sent; the bubble only shortens how much of it is drawn.
struct QuoteLine: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1).fill(Palette.mineText.opacity(0.5)).frame(width: 2)
            Text(MarkdownDoc.plainText(text)).font(.caption).lineLimit(3).opacity(0.8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(String(localized: "引用：\(text)"))
    }
}

/// Whether the reader is at the end of a bottom-anchored thread, so new rows follow only for a
/// reader there. Decided where the reader's scroll comes to rest, from the scroll position: rows
/// that grow do not change it, and a reader one screen up is not at the end even while the lazy
/// stack still keeps the end row built.
struct TracksEnd: ViewModifier {
    @Binding var atBottom: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase, context in
                switch phase {
                case .interacting:
                    atBottom = false
                case .idle:
                    let g = context.geometry
                    let end = g.contentSize.height + g.contentInsets.bottom - g.containerSize.height
                    // Within a point of the end: offsets settle on fractional values.
                    atBottom = g.contentOffset.y >= end - 1
                default:
                    break
                }
            }
        } else {
            content
        }
    }
}

/// Before iOS 18 there is no scroll phase: the end row's presence stands in for it.
struct EndMarker: ViewModifier {
    @Binding var atBottom: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
        } else {
            content.onAppear { atBottom = true }.onDisappear { atBottom = false }
                // The stack keeps a row that is only just off screen, so scrolling back to it
                // does not make it appear again.
                .onGeometryChange(for: Bool.self) { g in
                    guard let visible = g.bounds(of: .scrollView) else { return false }
                    return visible.intersects(CGRect(origin: .zero, size: g.size))
                } action: { visible in
                    if visible { atBottom = true }
                }
        }
    }
}

/// A tap on the conversation or a scroll into the keyboard puts the keyboard away.
struct HidesKeyboard: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { Self.hide() })
    }

    static func hide() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Calls `scroll` whenever the content's height changes while `following`.
struct FollowsGrowth: ViewModifier {
    var following: Bool
    var scroll: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, _ in
                if following { scroll() }
            }
        } else {
            content
        }
    }
}

/// The way back to the newest row for a reader scrolled up (a stray tap on the status bar scrolls
/// to the top): one tap, as in other chat apps.
struct JumpToEnd: View {
    var shown: Bool
    var action: () -> Void

    var body: some View {
        if shown {
            Button(action: action) {
                Image(systemName: "chevron.down").font(.body.weight(.medium)).frame(width: 30, height: 30)
            }
            .modifier(GlassCircle())
            .accessibilityLabel(String(localized: "回到最新"))
            .padding(12)
            .transition(.opacity)
        }
    }
}

private struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass).buttonBorderShape(.circle).tint(Palette.text)
        } else {
            content.buttonStyle(.bordered).buttonBorderShape(.circle).tint(Palette.text)
        }
    }
}
