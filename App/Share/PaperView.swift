// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import PocketCore
import SwiftUI

/// One message set on paper, for the image `TextImage` makes. Nothing scrolls or is cut: code wraps,
/// and a table that is too wide is set as wrapped columns or as one record per row. Sizes are fixed,
/// because the reader's text size is not the sender's. Every text is `fixedSize` vertically: SwiftUI
/// shortens a text to fit when it is offered less than its height. Teal is kept for links and the
/// foot. Display values (docs/constants.md).
struct PaperView: View {
    /// What a page can break between: the user's question, when they chose to include it, a block
    /// of the message, a picture.
    enum Part {
        case question(String)
        case block(MarkdownDoc.Block)
        case picture(TextImage.Picture)

        var isHeading: Bool { if case .block(let b) = self { b.isHeading } else { false } }
        /// Stays on the page of what follows it.
        var leads: Bool { if case .question = self { true } else { isHeading } }

        func gap(after last: Part?) -> CGFloat {
            guard let last else { return 0 }
            if case .block(let a) = last, case .block(let b) = self { return b.space(after: a) }
            return 24
        }
    }

    let part: Part

    nonisolated static let margin: CGFloat = 28
    nonisolated static let textWidth = TextImage.width - 2 * margin
    nonisolated static let body: CGFloat = 17
    nonisolated static let small: CGFloat = 15
    /// Between two blocks.
    nonisolated static let gap: CGFloat = 16
    /// Between list items, and between the blocks of one item.
    nonisolated static let itemGap: CGFloat = 10

    var body: some View {
        content
            .padding(.horizontal, Self.margin)
            .frame(width: TextImage.width, alignment: .leading)
            .foregroundStyle(Palette.text)
            .tint(Palette.brand)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .large)
    }

    @ViewBuilder
    private var content: some View {
        switch part {
        case .question(let q): note(q)
        case .block(let b): PaperBlock(block: b, width: Self.textWidth)
        case .picture(let p):
            if let image = p.image {
                // As wide as the text; a small picture keeps its size.
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: min(Self.textWidth, image.size.width), alignment: .leading)
            } else {
                note(String(localized: "图片没有载入：\(p.name)"))
            }
        }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.system(size: Self.small)).lineSpacing(7).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Palette.tertiary)
    }
}

private struct PaperBlocks: View {
    let blocks: [MarkdownDoc.Block]
    let width: CGFloat
    var gap = PaperView.gap

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in
                PaperBlock(block: b, width: width).padding(.top, i == 0 ? 0 : b.space(after: blocks[i - 1], gap: gap))
            }
        }
    }
}

private extension AttributedString {
    /// Inline code a little smaller: the monospaced letters look larger than the text around them.
    func quietCode(_ size: CGFloat) -> AttributedString {
        var a = self
        for r in runs where r.inlinePresentationIntent?.contains(.code) == true {
            a[r.range].font = .system(size: size * 0.9, design: .monospaced)
        }
        return a
    }
}

private extension MarkdownDoc.Block {
    var isHeading: Bool { if case .heading = self { true } else { false } }

    /// A heading stands closer to what follows it than to what came before. A table has no rule at
    /// its end, so it gets more room there.
    func space(after last: Self, gap: CGFloat = PaperView.gap) -> CGFloat {
        if last.isHeading { return 10 }
        if isHeading { return 28 }
        if case .table = last { return 24 }
        return gap
    }
}

private struct PaperBlock: View {
    let block: MarkdownDoc.Block
    /// The width it has, for code: its lines are wrapped before they are drawn.
    let width: CGFloat

    var body: some View {
        switch block {
        case let .heading(level, text):
            Text(text)
                .font(.system(size: level == 1 ? 24 : level == 2 ? 20 : PaperView.body, weight: .semibold))
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
        case let .paragraph(text):
            Text(text.quietCode(PaperView.body)).font(.system(size: PaperView.body)).lineSpacing(9).fixedSize(horizontal: false, vertical: true)
        case let .list(start, items):
            let column = markerWidth(start: start, items: items)
            VStack(alignment: .leading, spacing: PaperView.itemGap) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        marker(start: start, index: i, checked: item.checked).frame(width: column, alignment: .leading)
                        PaperBlocks(blocks: item.blocks, width: width - column - 9, gap: PaperView.itemGap)
                    }
                }
            }
        case let .quote(blocks):
            PaperBlocks(blocks: blocks, width: width - 16)
                .foregroundStyle(Palette.secondary)
                .padding(.leading, 16)
                .overlay(alignment: .leading) { Rectangle().fill(Palette.placeholder).frame(width: 2) }
        case let .code(_, text):
            let font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            Text(CodeWrap.wrap(text, width: width - 2 * 14, font: font))
                .font(Font(font))
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.cell)
                .border(Palette.hairline, width: 1)
        case let .table(t):
            PaperTable(table: t)
        case .rule:
            Rectangle().fill(Palette.hairline).frame(height: 1)
        }
    }

    /// One column for the markers of a list, so that its text lines up.
    private func markerWidth(start: Int?, items: [MarkdownDoc.Item]) -> CGFloat {
        if items.contains(where: { $0.checked != nil }) { return 20 }
        guard let start else { return 9 }
        let font = UIFont.monospacedDigitSystemFont(ofSize: PaperView.body, weight: .regular)
        return ("\(start + items.count - 1)." as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }

    @ViewBuilder
    private func marker(start: Int?, index: Int, checked: Bool?) -> some View {
        if let checked {
            Image(systemName: checked ? "checkmark.square" : "square").font(.system(size: PaperView.small)).foregroundStyle(Palette.secondary)
        } else if let start {
            Text("\(start + index).").font(.system(size: PaperView.body).monospacedDigit()).foregroundStyle(Palette.secondary)
        } else {
            Text("•").font(.system(size: PaperView.body)).foregroundStyle(Palette.secondary)
        }
    }
}

/// Hairline rows and no box. Natural widths when they fit, then wrapped columns, then one record
/// per row: more columns than this leave each about five Chinese characters.
private struct PaperTable: View {
    let table: MarkdownDoc.Table
    private static let wrappedColumns = 4

    var body: some View {
        ViewThatFits(in: .horizontal) {
            grid(wraps: false)
            if table.header.count <= Self.wrappedColumns { grid(wraps: true) } else { records }
        }
    }

    private func grid(wraps: Bool) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 10) {
            GridRow {
                ForEach(Array(table.header.enumerated()), id: \.offset) { i, c in
                    cell(c, i, wraps).fontWeight(.semibold).foregroundStyle(Palette.secondary)
                }
            }
            line(Palette.placeholder)
            // Rules between the rows; none under the last.
            ForEach(Array(table.rows.enumerated()), id: \.offset) { n, row in
                if n > 0 { line(Palette.hairline) }
                GridRow { ForEach(Array(row.enumerated()), id: \.offset) { i, c in cell(c, i, wraps) } }
            }
        }
        .font(.system(size: PaperView.small).monospacedDigit())
        .lineSpacing(5)
    }

    private func line(_ color: Color) -> some View {
        Rectangle().fill(color).frame(height: 1).gridCellUnsizedAxes(.horizontal)
    }

    private func cell(_ text: AttributedString, _ column: Int, _ wraps: Bool) -> some View {
        let align = table.align[column]
        return Text(text.quietCode(PaperView.small))
            .multilineTextAlignment(align == .center ? .center : align == .trailing ? .trailing : .leading)
            .fixedSize(horizontal: !wraps, vertical: true)
            // The longest column takes the width the others leave.
            .frame(maxWidth: wraps && column == longest ? .infinity : nil, alignment: align == .trailing ? .trailing : align == .center ? .center : .leading)
            .gridColumnAlignment(align == .center ? .center : align == .trailing ? .trailing : .leading)
    }

    private var longest: Int? {
        table.header.indices.max { a, b in width(a) < width(b) }
    }

    private func width(_ column: Int) -> Int {
        ([table.header] + table.rows).map { $0[column].characters.count }.max() ?? 0
    }

    private var records: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { n, row in
                if n > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(row.enumerated()), id: \.offset) { i, c in
                        if !c.characters.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(table.header[i]).foregroundStyle(Palette.secondary)
                                    .fixedSize(horizontal: false, vertical: true).frame(width: 84, alignment: .leading)
                                Text(c.quietCode(PaperView.small)).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
        .font(.system(size: PaperView.small).monospacedDigit())
    }
}

/// The foot of every image: whose it is, and the page when there are several.
struct PaperFoot: View {
    var page: Int
    var pages: Int

    static let height: CGFloat = 60

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
            HStack {
                if pages > 1 {
                    Text(verbatim: "\(page)/\(pages)").font(.system(size: 14).monospacedDigit()).foregroundStyle(Palette.tertiary)
                }
                Spacer()
                Text(verbatim: "Duoduo · openduo.ai").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.brand)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, PaperView.margin)
        .frame(width: TextImage.width, height: Self.height)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }
}
