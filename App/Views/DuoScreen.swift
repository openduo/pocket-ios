// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import PocketCore
import SwiftUI

/// The foldable's layouts other than one full-screen conversation (docs/design/iphone-duo.md).
@available(iOS 27.1, *)
struct DuoScreen: View {
    let layout: DuoLayout
    @ObservedObject var viewer: SessionViewer
    @Binding var sheet: ConversationView.Sheet?

    var body: some View {
        switch layout {
        case .side: SideScreen(viewer: viewer, sheet: $sheet)
        case .tabletop(let top, let gap): TabletopScreen(top: top, gap: gap, viewer: viewer, sheet: $sheet)
        case .tent, .phone, .full: TentScreen()
        }
    }
}

/// Open flat or as a book, landscape: the list on the leading side, the conversation picked in it
/// on the trailing side. The bar sits on the trailing vertical strip. Without the scope to see
/// sessions there is no list and 多多 takes the width.
///
/// The line between them drags to one of three widths (`ListWidth`) and, past the narrowest, puts
/// the list away; the button at the top left does the same and brings it back. The system arranges
/// the two: as a book each takes one side of the fold, whatever was chosen for open flat.
@available(iOS 27.1, *)
private struct SideScreen: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var viewer: SessionViewer
    @Binding var sheet: ConversationView.Sheet?
    @State private var bar = BarLayout()
    @AppStorage(Keys.listWidth) private var width = ListWidth.medium
    @AppStorage(Keys.listHidden) private var hidden = false

    var body: some View {
        NavigationStack {
            Group {
                if model.sessionsEnabled {
                    GeometryReader { g in split(g) }
                } else {
                    ThreadColumn(sheet: $sheet, strip: true)
                }
            }
            .background(Palette.background.ignoresSafeArea())
            .toolbar { NavBar(viewer: viewer, sheet: $sheet, bar: $bar, listShown: model.sessionsEnabled, strip: true) }
            .toolbar(removing: .title)
            .modifier(BarTitle())
        }
    }

    private func split(_ g: GeometryProxy) -> some View {
        let book = g.folded
        let share = hidden ? 0 : width.share
        let shown = book || share > 0
        return ArrangementView {
            SessionDrawer(viewer: viewer, sheet: $sheet, onHide: book ? nil : { hidden = true })
                // Narrower than its narrowest it is cut, not squeezed.
                .frame(minWidth: g.size.width * ListWidth.narrow.share, maxWidth: .infinity)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                .mask { Rectangle().ignoresSafeArea(edges: [.vertical, .leading]) }
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
                .splitArrangementLayoutRatio(share)
        } secondary: {
            conversation
                .environment(\.showList, shown ? nil : { hidden = false })
                .overlay(alignment: .leading) { if shown { Rectangle().fill(Palette.hairline).frame(width: 0.5).ignoresSafeArea() } }
        }
        .arrangementViewStyle(.split)
        .overlay(alignment: .leading) {
            if !book {
                ListGrip(total: g.size.width, width: hidden ? nil : width) { to in
                    if let to { width = to }
                    hidden = to == nil
                }
                .offset(x: g.size.width * share - ListGrip.size.width / 2)
            }
        }
    }

    /// 多多's thread stays built under an opened session, so coming back finds it where it was.
    private var conversation: some View {
        let open = viewer.state.openKey != nil
        return ZStack {
            ThreadColumn(sheet: $sheet, strip: true)
                .opacity(open ? 0 : 1)
                .allowsHitTesting(!open)
                .accessibilityHidden(open)
                .environment(\.offstage, open)
            if open { SessionPane(viewer: viewer) }
        }
        // The keyboard was up for the other conversation. It goes at once: its animation would carry
        // the rows of the new one across the screen.
        .onChange(of: viewer.state.openKey) { _, _ in
            UIView.performWithoutAnimation { HidesKeyboard.hide() }
        }
    }
}

/// The grip on the line beside the list. The list has fixed widths and changes in one step, without
/// an animation, when the finger passes from one to the next: every width in between would wrap the
/// whole conversation again on each frame, which stalls a long one.
@available(iOS 27.1, *)
private struct ListGrip: View {
    let total: CGFloat
    /// Nil while the list is put away.
    let width: ListWidth?
    let onChange: (ListWidth?) -> Void
    /// The share the drag began at.
    @State private var start: Double?

    var body: some View {
        Capsule().fill(start == nil ? Palette.placeholder : Palette.brand)
            .frame(width: 5, height: 56)
            .frame(width: Self.size.width, height: Self.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { v in
                    let from = start ?? width?.share ?? 0
                    if start == nil { start = from }
                    let to = ListWidth.settle(from + v.translation.width / total)
                    if to != width { onChange(to) }
                }
                .onEnded { _ in start = nil })
            .sensoryFeedback(.selection, trigger: width) { _, _ in start != nil }
            // Put away, it stays only for the drag that did it, which can still bring the list back.
            .opacity(width == nil && start == nil ? 0 : 1)
            .allowsHitTesting(width != nil || start != nil)
            .accessibilityElement()
            .accessibilityHidden(width == nil)
            .accessibilityLabel(String(localized: "会话列表宽度"))
            .accessibilityAdjustableAction { d in
                let all = ListWidth.allCases
                guard let width, let i = all.firstIndex(of: width) else { return }
                let to = i + (d == .increment ? 1 : -1)
                if all.indices.contains(to) { onChange(all[to]) }
            }
    }

    /// Touch area around the grip, across the line: a fingertip wide (44 pt), and tall enough to
    /// find without aiming. Display only.
    static let size = CGSize(width: 44, height: 160)
}

/// Half-folded on a surface: the upright half only displays the room; everything touched is in
/// the lower half. A session rises from the bottom and pushes 多多 up behind the fold.
@available(iOS 27.1, *)
private struct TabletopScreen: View {
    @EnvironmentObject var model: AppModel
    let top: CGFloat
    let gap: CGFloat
    @ObservedObject var viewer: SessionViewer
    @Binding var sheet: ConversationView.Sheet?

    var body: some View {
        let open = viewer.state.openKey != nil
        VStack(spacing: 0) {
            BigRoom().frame(height: top)
            Color.clear.frame(height: gap)
            RoomControls {
                if model.sessionsEnabled {
                    if open {
                        AmbientControl(icon: "chevron.down", label: String(localized: "回到多多"), fill: Palette.chip, fg: Palette.text,
                                       size: 52) { withAnimation(.smooth(duration: 0.4)) { viewer.closeSession() } }
                    } else {
                        AmbientControl(icon: "line.3.horizontal", label: String(localized: "会话"), fill: Palette.chip, fg: Palette.text,
                                       size: 52) { withAnimation(.snappy) { viewer.openDrawer() } }
                    }
                }
            } trailing: {}
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            GeometryReader { g in
                Group {
                    if open {
                        SessionPane(viewer: viewer, onPullDown: { viewer.closeSession() }).transition(.move(edge: .bottom))
                    } else {
                        ThreadColumn(sheet: $sheet).transition(.move(edge: .top))
                    }
                }
                .overlay(alignment: .bottom) { BottomDrawer(viewer: viewer, height: g.size.height) }
            }
            // The fold between the room and the conversation: a hairline, and rows scroll out
            // softly under it instead of being cut at the controls.
            .safeAreaBar(edge: .top, spacing: 0) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
            .scrollEdgeEffectStyle(.soft, for: .top)
            // Cut at the fold only: the drawer runs on under the home indicator.
            .mask { Rectangle().ignoresSafeArea(edges: .bottom) }
        }
        .background(Palette.background.ignoresSafeArea())
        .animation(.smooth(duration: 0.4), value: viewer.state.openKey)
        .animation(.snappy, value: viewer.state.drawerOpen)
    }
}

/// The outer display in landscape: the big room with its own controls; 对话 opens the thread.
@available(iOS 27.1, *)
private struct TentScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var thread = false

    var body: some View {
        BigRoom(controls: true) { thread = true }
            .background(Palette.background.ignoresSafeArea())
            .sheet(isPresented: $thread) {
                NavigationStack {
                    // The settings and Passport sheets open from the full screen, not from here.
                    ThreadColumn(sheet: .constant(nil))
                        .navigationTitle(String(localized: "多多"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button(String(localized: "完成")) { thread = false } }
                }
                .overlay { if model.holding { HoldOverlay() } }
            }
            // Something shared into the app lands in the composer, which is not on this screen.
            .onChange(of: model.sharesTaken) { _, _ in thread = true }
    }
}

/// An opened session under its own title: beside the list, or on the table, where it rises from
/// the bottom and pulling its top down closes it.
@available(iOS 27.1, *)
private struct SessionPane: View {
    @ObservedObject var viewer: SessionViewer
    var onPullDown: (() -> Void)?
    @Environment(\.showList) private var showList

    var body: some View {
        VStack(spacing: 0) {
            if onPullDown != nil {
                Capsule().fill(Palette.placeholder).frame(width: 44, height: 5)
                    .frame(maxWidth: .infinity).padding(.top, 8)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 12) {
                if let showList { ListButton(label: String(localized: "会话列表"), action: showList) }
                SessionTitle(viewer: viewer, alignment: .leading)
            }
                .frame(maxWidth: .infinity, minHeight: RoomStrip.height, alignment: .leading)
                .padding(.horizontal, 14)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
            SessionColumn(viewer: viewer, onPullDown: onPullDown)
        }
        .background(Palette.background.ignoresSafeArea())
    }
}

/// The session list rising from the bottom over the lower half while the drawer is open; picking
/// a row opens the session in its place. The list rises; the dimming fades in place, and a tap on
/// it closes the drawer.
@available(iOS 27.1, *)
private struct BottomDrawer: View {
    @ObservedObject var viewer: SessionViewer
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .bottom) {
            if viewer.state.drawerOpen {
                DrawerScrim(viewer: viewer, opacity: 0.18)
                SessionDrawer(viewer: viewer)
                    .frame(height: height)
                    .mask {
                        UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                            .ignoresSafeArea(edges: .bottom)
                    }
                    // One shadow for the panel, not one per row.
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.15), radius: 12, y: -4)
                    .transition(.move(edge: .bottom))
            }
        }
        // Closed, the overlay is empty and lets every touch through.
        .allowsHitTesting(viewer.state.drawerOpen)
    }
}
