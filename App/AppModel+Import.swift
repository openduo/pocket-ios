// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import Foundation
import PocketCore
import UIKit
import UniformTypeIdentifiers

/// Attachments on their way into the composer: from its own pickers, the pasteboard and the share
/// extension's inbox.
extension AppModel {
    struct Import {
        var source: DraftFiles.Source
        var name: String
        var type: UTType?
        /// Make an image the channel cannot show inline a JPEG (photos; a picked file is sent as is).
        var convert = true
    }

    /// Adds the items as chips, in order. Files are measured, moved and converted off the main
    /// thread; `done` runs when all of them have left their source.
    func addImports(_ items: [Import], done: (@Sendable () -> Void)? = nil) {
        guard !items.isEmpty else { done?(); return }
        let previous = importing
        importing = Task {
            await previous?.value
            for item in items {
                let state = chat.room
                let outcome = await Task.detached {
                    await DraftFiles.take(item.source, name: item.name, type: item.type, convert: item.convert, state: state)
                }.value
                switch outcome {
                case .ready(let file, let name, let mime, let size, let thumbnail):
                    let chip = DraftChip(name: name, mime: mime, size: size, thumbnail: thumbnail, file: file)
                    chips.append(chip)
                    upload(chip.id)
                case .refused(let name, let mime, let size, let verdict):
                    chips.append(DraftChip(name: name, mime: mime, size: size, state: .failed(Self.refusalText(verdict))))
                    Haptics.warn()
                case .unreadable:
                    toast = String(localized: "读不了这个文件")
                }
            }
            done?()
        }
    }

    /// Moves complete shares from the extension's inbox into the composer: files as chips, text
    /// into the draft. A share leaves the inbox before its files are looked at, so none is ever
    /// taken twice.
    func importShares() {
        ShareInbox.removeAbandoned()
        let shares = ShareInbox.pending()
        guard !shares.isEmpty else { return }
        for (inbox, share) in shares {
            guard let dir = try? DraftFiles.newURL(""), (try? FileManager.default.moveItem(at: inbox, to: dir)) != nil else {
                AppLog.shared.log("share_import_error", ["files": share.files.count])
                ShareInbox.remove(inbox)
                toast = String(localized: "读不了这个文件")
                continue
            }
            addImports(share.files.map { f in
                Import(source: .owned(dir.appendingPathComponent(f.file)), name: f.name, type: UTType(f.type))
            }) { DraftFiles.remove(dir) }
            if let t = share.text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                draftText = draftText.isEmpty ? t : draftText + "\n" + t
                // The draft is hidden in hold-to-talk mode.
                voiceInput = false
            }
            AppLog.shared.log("share_imported", ["files": share.files.count, "text": share.text != nil])
        }
        // Whatever covers the composer gives way: the call view, an opened session, the tent.
        ambientExpanded = false
        SessionViewer.shared.showRoom()
        sharesTaken += 1
    }

    /// Uploads the chip's file. Without the room's state the channel's limit is not known, so the
    /// chip waits on disk until the state arrives (`uploadWaiting`).
    func upload(_ id: UUID) {
        guard let i = chips.firstIndex(where: { $0.id == id }), let file = chips[i].file else { return }
        guard let state = chat.room else {
            chips[i].state = .waiting
            return
        }
        if chips[i].isVideo, case .tooLarge(let limit) = UploadPolicy.check(size: chips[i].size, state: state) {
            return shrink(id, file, limit: limit)
        }
        let request = StreamRequest()
        // Leaving the app does not end the upload while iOS grants time. When that runs out the
        // upload fails, so the chip offers a retry instead of a transfer frozen half way.
        let background = BackgroundTask(name: "pocket.upload", onExpire: request.cancel)
        background.begin()
        chips[i].state = .uploading
        chips[i].request = request
        let chip = chips[i]
        let client = ChannelClient(settings: settings, tuning: PocketTuning.load())
        Task {
            let outcome = await client.upload(request, name: chip.name, mime: chip.mime, file: file, size: chip.size, state: state)
            background.end()
            guard let j = chips.firstIndex(where: { $0.id == id }) else { return }
            chips[j].request = nil
            switch outcome {
            case .uploaded(let a):
                chips[j].state = .uploaded(a)
                // The thread shows it from here instead of downloading it back.
                await AttachmentCache.shared.keep(file, as: a)
                // Still there when the cache had it already; the chip may be gone by now.
                DraftFiles.remove(file)
                if let k = chips.firstIndex(where: { $0.id == id }) { dropFile(k) }
            case .tooLarge(let limit):
                chips[j].state = .failed(UploadPolicy.limitText(limit))
                dropFile(j)
                Haptics.warn()
            case .disabled:
                chips[j].state = .failed(Self.refusalText(.disabled))
                Haptics.warn()
            case .failed(let why):
                AppLog.shared.log("upload_error", ["err": why])
                chips[j].state = .failed(String(localized: "上传失败 · 轻点重试"))
            }
        }
    }

    /// Makes a video fit the limit, then uploads it. It can be cancelled like an upload. iOS stops
    /// an export when the app leaves the screen; the chip then offers a retry.
    private func shrink(_ id: UUID, _ file: URL, limit: Int) {
        guard let i = chips.firstIndex(where: { $0.id == id }), let to = try? DraftFiles.newURL("mp4") else { return }
        chips[i].state = .shrinking(0)
        chips[i].export = Task {
            var failure: String?
            do {
                try await VideoFit.shrink(file, to: to, limit: limit) { p in
                    Task { @MainActor in
                        guard let j = self.chips.firstIndex(where: { $0.id == id }),
                              case .shrinking = self.chips[j].state else { return }
                        self.chips[j].state = .shrinking(p)
                    }
                }
            } catch is CancellationError {
                return DraftFiles.remove(to)
            } catch VideoFit.Failure.tooLong {
                failure = String(localized: "视频太长，压缩后也放不下")
            } catch {
                AppLog.shared.log("video_shrink_error", ["err": "\(error)"])
                failure = String(localized: "压缩失败 · 轻点重试")
            }
            guard let j = chips.firstIndex(where: { $0.id == id }) else { return DraftFiles.remove(to) }
            chips[j].export = nil
            if let failure {
                DraftFiles.remove(to)
                chips[j].state = .failed(failure)
                Haptics.warn()
                return
            }
            let size = DraftFiles.size(to) ?? 0
            AppLog.shared.log("video_shrunk", ["from": chips[j].size, "to": size])
            DraftFiles.remove(file)
            chips[j].file = to
            chips[j].size = size
            chips[j].mime = "video/mp4"
            chips[j].name = (chips[j].name as NSString).deletingPathExtension + ".mp4"
            upload(id)
        }
    }

    /// The room's state arrived: the chips that waited for its limit go out.
    func uploadWaiting() {
        for c in chips where c.state == .waiting { upload(c.id) }
    }

    /// Takes a chip out of the draft and ends its upload.
    func removeChip(_ id: UUID) {
        guard let i = chips.firstIndex(where: { $0.id == id }) else { return }
        let chip = chips.remove(at: i)
        chip.request?.cancel()
        chip.export?.cancel()
        DraftFiles.remove(chip.file)
    }

    private func dropFile(_ i: Int) {
        DraftFiles.remove(chips[i].file)
        chips[i].file = nil
    }

    private static func refusalText(_ v: UploadPolicy.Verdict) -> String {
        if case .tooLarge(let limit) = v { return UploadPolicy.limitText(limit) }
        return String(localized: "频道没有开启上传")
    }
}
