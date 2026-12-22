// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import Foundation
import PocketCore

/// The session viewer (devices with the `sessions` or `notify` scope): the drawer's list and the
/// opened session, carried on the room's `/live` connection. State and frame rules are
/// `SessionViewerState`; this sends its frames and publishes it for the views.
///
/// The channel polls the daemon only while a connection watches, and this is UI-only: the watch
/// ends when the app leaves the foreground and is sent again when it returns.
@MainActor
final class SessionViewer: ObservableObject {
    /// Reached from `/live` callbacks off the main actor; only its nonisolated methods are used
    /// there.
    nonisolated static let shared = SessionViewer()

    @Published private(set) var state: SessionViewerState
    /// 多多 answered while another session was being read; its row in the list says so.
    @Published private(set) var roomNews = false
    /// Notifications half written, by session. Kept here so they outlive the view: folding the
    /// phone and switching sessions both build a new one. Not published: only the input reads them.
    private(set) var drafts: [String: String] = [:]
    /// The text of the notification in flight, to clear its draft once delivered.
    private var sending: String?
    private var active = true

    nonisolated private init() {
        let seen = UserDefaults.standard.data(forKey: Keys.seenSessions).flatMap { try? JSONDecoder().decode(SeenSessions.self, from: $0) }
        _state = Published(initialValue: SessionViewerState(seen: seen ?? SeenSessions()))
    }

    func openDrawer() { mutate { $0.openDrawer() } }
    func closeDrawer() { mutate { $0.closeDrawer() } }
    func open(_ key: String) { mutate { $0.open(key) } }
    func closeSession() { mutate { $0.closeSession() } }
    /// Back to the room thread: the session and the drawer close.
    func showRoom() { mutate { $0.showRoom() } }
    func drawEarlier() { mutate { $0.drawEarlier(); return nil } }
    func trimDrawn() { mutate { $0.trimDrawn(); return nil } }
    /// The layout keeps the list on screen (the open foldable in landscape).
    func setPinned(_ on: Bool) { mutate { $0.setPinned(on) } }

    /// Sends the open session's draft as a notification; the outcome arrives in
    /// `state.notifyOutcome`, and a delivered draft is cleared.
    func notify() {
        guard let key = state.openKey, let text = drafts[key] else { return }
        mutate { s in
            let frame = s.notify(text, id: UUID().uuidString)
            if frame != nil { sending = text }
            return frame
        }
    }

    func setDraft(_ text: String, for key: String) { drafts[key] = text.isEmpty ? nil : text }

    /// A new answer from 多多 landed in the room.
    func roomReplied() { if state.openKey != nil { roomNews = true } }

    private func mutate(_ f: (inout SessionViewerState) -> [String: Any]?) {
        var s = state
        let frame = f(&s)
        publish(s)
        if let frame { send(frame) }
    }

    private func publish(_ s: SessionViewerState) {
        guard s != state else { return }
        if s.pendingNotify == nil, state.pendingNotify != nil {
            // Text typed after the send stays.
            if s.notifyOutcome == .sent, let key = s.notifyKey, drafts[key] == sending { drafts[key] = nil }
            sending = nil
        }
        if s.seen != state.seen, !demo { UserDefaults.standard.set(try? JSONEncoder().encode(s.seen), forKey: Keys.seenSessions) }
        if s.openKey == nil { roomNews = false }
        state = s
    }

    private var demo: Bool {
        #if DEBUG
        Demo.active
        #else
        false
        #endif
    }

    private func send(_ frame: [String: Any]) {
        guard active else { return }
        #if DEBUG
        if Demo.active { return Demo.answer(frame, to: self) }
        #endif
        AmbientController.shared.live.send(json: frame)
    }

    /// Foreground and background: the watch follows the screen.
    func setActive(_ a: Bool) {
        guard a != active else { return }
        if !a, state.watching { send(["type": "sessions_unwatch"]) }
        if !a { mutate { $0.dropPendingNotify(); return nil } }
        active = a
        if a { mutate { $0.returned(); return nil } }
        if a, state.watching { send(state.watchFrame) }
    }

    /// A viewer frame from `/live` (any thread).
    nonisolated func frame(_ f: [String: Any]) {
        guard let event = SessionEvent.decode(f) else { return }
        Task { @MainActor in
            guard active else { return }
            var s = state
            if s.apply(event) { publish(s) }
        }
    }

    /// A new `/live` connection opened (any thread): it starts unwatched.
    nonisolated func liveOpened() {
        Task { @MainActor in
            mutate { $0.dropPendingNotify(); return nil }
            if state.watching { send(state.watchFrame) }
        }
    }

    /// Pairing changed or the device lost its scope: nothing of the old view stays.
    func reset() {
        drafts = [:]
        mutate { $0.reset() }
    }
}
