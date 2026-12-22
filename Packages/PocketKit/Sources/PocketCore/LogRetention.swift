// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import Foundation

/// How long the app keeps its log files.
public enum LogRetention {
    /// Seven days: long enough to cover a report about the past week. Change it here only.
    public static let days = 7

    /// Removes the log files in `directory` (`.jsonl` event logs, `.json` system reports) that were
    /// last written more than `days` ago.
    public static func prune(_ directory: URL, now: Date = Date()) {
        guard let limit = Calendar(identifier: .gregorian).date(byAdding: .day, value: -days, to: now) else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in files where ["jsonl", "json"].contains(f.pathExtension) {
            guard let written = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  written < limit else { continue }
            try? FileManager.default.removeItem(at: f)
        }
    }
}
