// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import PocketCore
import SwiftUI

/// One message set on paper, for the image `TextImage` makes. Nothing scrolls or is cut: code wraps,
/// and a table that is too wide is set as wrapped columns or as one record per row. Sizes are fixed,
/// because the reader's text size is not the sender's. Every text is `fixedSize` vertically: SwiftUI
/// shortens a text to fit when it is offered less than its height. Display values (docs/constants.md).
struct PaperView: View {
    let blocks: [MarkdownDoc.Block]
    /// The user's message the answer belongs to, when they chose to include it.
    var question: String?

    static let margin: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let question {
                Text(question)
                    .font(.system(size: 14))
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Palette.secondary)
                    .padding(.leading, 14)
                    .overlay(alignment: .leading) { Rectangle().fill(Palette.brand).frame(width: 2) }
            }
            PaperBlocks(blocks: blocks)
        }
        .padding(.horizontal, Self.margin)
        .frame(width: TextImage.width, alignment: .leading)
        .foregroundStyle(Palette.text)
        .tint(Palette.brand)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }
}

private struct PaperBlocks: View {
    let blocks: [MarkdownDoc.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in
                PaperBlock(block: b)
                    // A heading belongs to what follows it.
                    .padding(.top, i > 0 && b.isHeading ? 9 : 0)
            }
        }
    }
}

private extension MarkdownDoc.Block {
    var isHeading: Bool { if case .heading = self { true } else { false } }
}

private struct PaperBlock: View {
    let block: MarkdownDoc.Block

    var body: some View {
        switch block {
        case let .heading(level, text):
            Text(text)
                .font(.system(size: level == 1 ? 23 : level == 2 ? 19 : 16.5, weight: .semibold))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        case let .paragraph(text):
            Text(text).font(.system(size: 16)).lineSpacing(8).fixedSize(horizontal: false, vertical: true)
        case let .list(start, items):
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        marker(start: start, index: i, checked: item.checked)
                        PaperBlocks(blocks: item.blocks)
                    }
                }
            }
        case let .quote(blocks):
            PaperBlocks(blocks: blocks)
                .foregroundStyle(Palette.secondary)
                .padding(.leading, 16)
                .overlay(alignment: .leading) { Rectangle().fill(Palette.brand).frame(width: 2) }
        case let .code(_, text):
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.theirsFill)
        case let .table(t):
            PaperTable(table: t)
        case .rule:
            Rectangle().fill(Palette.hairline).frame(height: 1)
        }
    }

    @ViewBuilder
    private func marker(start: Int?, index: Int, checked: Bool?) -> some View {
        if let checked {
            Image(systemName: checked ? "checkmark.square" : "square").font(.system(size: 14)).foregroundStyle(Palette.brand)
        } else if let start {
            Text("\(start + index).").font(.system(size: 16).monospacedDigit()).foregroundStyle(Palette.secondary)
        } else {
            Text("•").font(.system(size: 16)).foregroundStyle(Palette.secondary)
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
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 8) {
            GridRow {
                ForEach(Array(table.header.enumerated()), id: \.offset) { i, c in
                    cell(c, i, wraps).fontWeight(.semibold).foregroundStyle(Palette.secondary)
                }
            }
            line(Palette.hairline)
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                GridRow { ForEach(Array(row.enumerated()), id: \.offset) { i, c in cell(c, i, wraps) } }
                line(Palette.theirsFill)
            }
        }
        .font(.system(size: 14).monospacedDigit())
        .lineSpacing(4)
    }

    private func line(_ color: Color) -> some View {
        Rectangle().fill(color).frame(height: 1).gridCellUnsizedAxes(.horizontal)
    }

    private func cell(_ text: AttributedString, _ column: Int, _ wraps: Bool) -> some View {
        let align = table.align[column]
        return Text(text)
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
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(row.enumerated()), id: \.offset) { i, c in
                        if !c.characters.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(table.header[i]).foregroundStyle(Palette.secondary)
                                    .fixedSize(horizontal: false, vertical: true).frame(width: 84, alignment: .leading)
                                Text(c).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
        }
        .font(.system(size: 14).monospacedDigit())
    }
}

/// The foot of every image: the mark, the name, and the page when there are several.
struct PaperFoot: View {
    var page: Int
    var pages: Int

    static let height: CGFloat = 62

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
            HStack(spacing: 8) {
                LogoStill().frame(width: 22, height: 22)
                Text(String(localized: "多多")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
                Spacer()
                if pages > 1 {
                    Text(verbatim: "\(page)/\(pages)").font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.tertiary)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, PaperView.margin)
        .frame(width: TextImage.width, height: Self.height)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }
}
