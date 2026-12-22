// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import XCTest
@testable import PocketCore

final class StorageTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testDirectoryIsCreatedAndLeftOutOfBackups() throws {
        let state = dir.appendingPathComponent("tsnet", isDirectory: true)
        try LocalOnly.directory(state)
        XCTAssertEqual(try URL(fileURLWithPath: state.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        // Again on the next launch, with files in it.
        try Data("k".utf8).write(to: state.appendingPathComponent("key"))
        try LocalOnly.directory(state)
        XCTAssertEqual(try URL(fileURLWithPath: state.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: state.appendingPathComponent("key").path))
    }

    func testLogsOlderThanTheRetentionAreRemoved() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        func file(_ name: String, daysAgo: Double) throws {
            let u = dir.appendingPathComponent(name)
            try Data("x".utf8).write(to: u)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-daysAgo * day)], ofItemAtPath: u.path)
        }
        try file("pocket-old.jsonl", daysAgo: 7.01)
        try file("metrics-old.json", daysAgo: 30)
        try file("pocket-week.jsonl", daysAgo: 6.99)
        try file("pocket-now.jsonl", daysAgo: 0)
        try file("note.txt", daysAgo: 30)   // not a log: the user can put files here
        LogRetention.prune(dir, now: now)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(),
                       ["note.txt", "pocket-now.jsonl", "pocket-week.jsonl"])
    }
}
