// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import Foundation
import PocketCore
import UIKit
import UniformTypeIdentifiers

/// The composer's attachments on disk. An attachment stays a file from the moment it is shared or
/// picked until it has been uploaded, and is read only once its size has passed the channel's
/// limit. So one that waits for the limit costs no memory, whatever its size. The directory is
/// temporary and emptied at launch: drafts do not outlive the process.
enum DraftFiles {
    static let directory = FileManager.default.temporaryDirectory.appendingPathComponent("drafts", isDirectory: true)

    static func removeAll() { try? FileManager.default.removeItem(at: directory) }

    static func remove(_ url: URL?) {
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    /// Read from the file system each time: a URL keeps the resource values it has read before.
    static func size(_ url: URL) -> Int? {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue
    }

    /// A new path in the directory, with the extension that names the file's type.
    static func newURL(_ ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(UUID().uuidString)
        return ext.isEmpty ? url : url.appendingPathExtension(ext)
    }

    /// Something to attach, before its bytes are looked at.
    enum Source {
        /// Bytes the app was handed: a pasted image, the camera's photo.
        case data(Data)
        /// A file of the app's own, moved in.
        case owned(URL)
        /// A file of another app, copied in.
        case picked(URL)
    }

    enum Outcome {
        case ready(file: URL, name: String, mime: String, size: Int, thumbnail: UIImage?)
        /// Too large, or uploads are off: the file was not read.
        case refused(name: String, mime: String, size: Int, UploadPolicy.Verdict)
        case unreadable
    }

    /// Image types the channel shows inline (`INLINE_ATTACHMENT_MIME`); other images become JPEG
    /// when `convert` is set.
    private static let inlineImageMIME: Set<String> = ["image/png", "image/jpeg", "image/gif", "image/webp"]

    /// Longest side of a chip's thumbnail in pixels: the 64 pt chip at 3x, filled by images up to
    /// twice as long as they are wide.
    private static let thumbnailPixels: CGFloat = 64 * 3 * 2

    /// Brings one attachment into the directory. Its size is compared with the channel's limit
    /// first; an image the channel cannot show is not sent as it is, so there the JPEG made from
    /// it is what counts. Blocking.
    static func take(_ source: Source, name: String, type: UTType?, convert: Bool, state: RoomState?) async -> Outcome {
        let mime = type?.preferredMIMEType ?? "application/octet-stream"
        let isImage = type?.conforms(to: .image) == true
        do {
            var from: URL
            var scoped = false
            switch source {
            case .data(let d):
                from = try newURL(type?.preferredFilenameExtension ?? "")
                try d.write(to: from)
            case .owned(let u): from = u
            case .picked(let u):
                from = u
                scoped = u.startAccessingSecurityScopedResource()
            }
            let original = from
            defer { if scoped { original.stopAccessingSecurityScopedResource() } }
            var mine = true
            if case .picked = source { mine = false }

            if convert, isImage, !inlineImageMIME.contains(mime), let image = UIImage(contentsOfFile: from.path),
               let jpeg = image.jpegData(compressionQuality: Composer.photoJPEGQuality) {
                if mine { remove(from) }
                from = try newURL("jpg")
                try jpeg.write(to: from)
                return await checked(from, (name as NSString).deletingPathExtension + ".jpg", "image/jpeg", state)
            }
            guard let size = size(from) else { return .unreadable }
            let verdict = verdict(size, mime, state)
            guard verdict == .ok else {
                if mine { remove(from) }
                return .refused(name: name, mime: mime, size: size, verdict)
            }
            if case .data = source { return await checked(from, name, mime, state) }
            let to = try newURL(from.pathExtension)
            if mine { try FileManager.default.moveItem(at: from, to: to) } else { try FileManager.default.copyItem(at: from, to: to) }
            return await checked(to, name, mime, state)
        } catch {
            AppLog.shared.log("attachment_error", ["err": (error as NSError).domain, "code": (error as NSError).code])
            return .unreadable
        }
    }

    /// `file` is in the directory; it is dropped again when it is over the limit.
    private static func checked(_ file: URL, _ name: String, _ mime: String, _ state: RoomState?) async -> Outcome {
        guard let size = size(file) else { return .unreadable }
        let verdict = verdict(size, mime, state)
        guard verdict == .ok else {
            remove(file)
            return .refused(name: name, mime: mime, size: size, verdict)
        }
        let thumbnail = mime.hasPrefix("image/") ? downsampled(file, maxPixel: thumbnailPixels)
            : mime.hasPrefix("video/") ? await VideoFit.poster(file, maxPixel: thumbnailPixels)?.image : nil
        return .ready(file: file, name: name, mime: mime, size: size, thumbnail: thumbnail)
    }

    /// The channel's limit for the file as it is. A video over it comes in anyway: it is made
    /// smaller before it is uploaded (`VideoFit`).
    private static func verdict(_ size: Int, _ mime: String, _ state: RoomState?) -> UploadPolicy.Verdict {
        let v = UploadPolicy.check(size: size, state: state)
        if case .tooLarge = v, mime.hasPrefix("video/") { return .ok }
        return v
    }
}
