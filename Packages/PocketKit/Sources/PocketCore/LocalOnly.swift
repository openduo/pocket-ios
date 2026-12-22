// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import Foundation

/// Directories whose content belongs to this phone alone.
public enum LocalOnly {
    /// Creates `url` when it is missing and leaves it, with everything in it, out of iCloud and
    /// computer backups. Set on every launch: a directory made by an earlier version has no mark.
    public static func directory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
