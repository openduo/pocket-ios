// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

/// The newest rows of a thread, which the view lays out together with their real heights. The rows
/// before them are built when the reader scrolls up, or asks for them (`earlier`).
public struct ThreadTail: Equatable, Sendable {
    /// Rows laid out at first. Display only (docs/constants.md).
    public static let page = 15
    /// The first row of the tail; new rows join its end.
    private var first: String?

    public init() {}

    public func start<Row: Identifiable>(in rows: [Row]) -> Int where Row.ID == String {
        first.flatMap { id in rows.lastIndex { $0.id == id } } ?? max(0, rows.count - Self.page)
    }

    /// Call when the rows change. A tail grown past two pages is cut back to one, only while the
    /// reader is at the end, where the rows that leave it are off screen.
    public mutating func keep<Row: Identifiable>(_ rows: [Row], atEnd: Bool) where Row.ID == String {
        if atEnd, rows.count - start(in: rows) > 2 * Self.page { first = nil }
        let i = start(in: rows)
        first = rows.indices.contains(i) ? rows[i].id : nil
    }

    /// Takes one more page into the tail.
    public mutating func earlier<Row: Identifiable>(_ rows: [Row]) where Row.ID == String {
        let i = max(0, start(in: rows) - Self.page)
        first = rows.indices.contains(i) ? rows[i].id : nil
    }
}
