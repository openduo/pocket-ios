// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import PocketCore
import SwiftUI

/// A message to share as an image.
struct SharedText: Identifiable {
    let id = UUID()
    var blocks: [MarkdownDoc.Block]
    /// The user's message it answers, offered in the preview and off at first: the image leaves the
    /// phone, and the question is the user's own words.
    var question: String?
}

/// The image as it will go out, then the system share sheet.
struct ShareTextSheet: View {
    let shared: SharedText
    @State private var withQuestion = false
    @State private var pages: [URL] = []
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(pages, id: \.self) { url in
                        if let image = UIImage(contentsOfFile: url.path) {
                            Image(uiImage: image).resizable().scaledToFit()
                                .overlay(Rectangle().stroke(Palette.hairline, lineWidth: 0.5))
                        }
                    }
                }
                .frame(maxWidth: TextImage.width)
                .padding(16)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "图片预览"))
            }
            .overlay { if failed { Text(String(localized: "生成图片失败")).foregroundStyle(Palette.secondary) } }
            .background(Palette.grouped)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 12) {
                    if shared.question != nil {
                        Toggle(String(localized: "带上我的提问"), isOn: $withQuestion).tint(Palette.brand)
                    }
                    ShareLink(items: pages) {
                        Text(pages.count > 1 ? String(localized: "分享 \(pages.count) 张图片") : String(localized: "分享"))
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(pages.isEmpty)
                }
                .frame(maxWidth: TextImage.width)
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(Palette.background)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
            }
            .navigationTitle(String(localized: "分享为图片"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "关闭")) { dismiss() } }
            }
        }
        .onChange(of: withQuestion, initial: true) { render() }
    }

    private func render() {
        do {
            pages = try TextImage.render(shared.blocks, question: withQuestion ? shared.question : nil)
            failed = false
        } catch {
            pages = []
            failed = true
            AppLog.shared.log("text_image_error", ["err": "\(error)"])
        }
    }
}

/// The two ways a message leaves the app, in its long-press menu. They are apart because WeChat
/// refuses a share that has text in it, alone or beside an image.
struct ShareTextActions: View {
    let text: String
    let asImage: () -> Void

    var body: some View {
        Button(action: asImage) { Label(String(localized: "分享为图片"), systemImage: "photo") }
        ShareLink(item: text) { Label(String(localized: "分享文字"), systemImage: "square.and.arrow.up") }
    }
}
