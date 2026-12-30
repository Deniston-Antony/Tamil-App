import AppKit
import AVFoundation
import UniformTypeIdentifiers

/// Pictures, sounds and short videos that people here add to a word.
extension Library {
    public static let longestVideo = 60.0

    public func media(for word: Word) throws -> [MediaItem] {
        try db.rows("SELECT * FROM media WHERE word_key = ? ORDER BY id", [word.key]).compactMap {
            guard let type = MediaType(rawValue: $0.string("type")) else { return nil }
            return MediaItem(id: $0.int("id"), type: type, file: folder.appending(path: "Media/\($0.string("file"))"), credit: $0.string("credit"), addedBy: $0.string("added_by"))
        }
    }

    /// Copies a file into the app's own folder. Big pictures and videos are made smaller to save space.
    @discardableResult
    public func addMedia(_ source: URL, to word: Word, credit: String = "", by profile: Profile) async throws -> MediaItem {
        guard let type = UTType(filenameExtension: source.pathExtension) else { throw AppError.problem("That kind of file is not supported.") }
        let base = UUID().uuidString.lowercased(), target: URL, kind: MediaType
        if type.conforms(to: .image) {
            kind = .picture; target = folder.appending(path: "Media/\(base).jpg")
            try Pictures.shrink(source).write(to: target, options: .atomic)
        } else if type.conforms(to: .audio) {
            kind = .audio; target = folder.appending(path: "Media/\(base).\(source.pathExtension.lowercased())")
            guard try await AVURLAsset(url: source).load(.isPlayable) else { throw AppError.problem("That sound file cannot be played.") }
            try FileManager.default.copyItem(at: source, to: target)
        } else if type.conforms(to: .movie) {
            kind = .video; target = folder.appending(path: "Media/\(base).mp4")
            let asset = AVURLAsset(url: source)
            guard try await asset.load(.duration).seconds <= Self.longestVideo + 0.5 else {
                throw AppError.problem("காணொளி 60 வினாடிக்கு மேல் இருக்கக் கூடாது. Please choose a video of 60 seconds or less.")
            }
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset960x540) else { throw AppError.problem("That video cannot be read.") }
            export.metadataItemFilter = .forSharing()  // leaves out where the video was taken
            try await export.export(to: target, as: .mp4)
        } else {
            throw AppError.problem("Please choose a picture, sound or video file.")
        }
        let id = try db.insert("INSERT INTO media(word_key, type, file, credit, added_by, at) VALUES(?,?,?,?,?,?)",
                               [word.key, kind.rawValue, target.lastPathComponent, TamilText.tidy(credit), profile.name, Date.now.timeIntervalSince1970])
        return MediaItem(id: id, type: kind, file: target, credit: TamilText.tidy(credit), addedBy: profile.name)
    }

    public func removeMedia(_ item: MediaItem) throws {
        try db.rows("DELETE FROM media WHERE id = ?", [item.id])
        try? FileManager.default.removeItem(at: item.file)
    }
}

public enum Pictures {
    /// A JPEG no larger than `side` points on its longest side. Location data in the photo is dropped.
    public static func shrink(_ url: URL, side: Int = 1600) throws -> Data {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { throw AppError.problem("That picture cannot be read.") }
        return data
    }

    /// A picture file dropped on a text box arrives there as its path. Finds it by comparing the text before and after.
    public static func dropped(_ old: String, _ new: String) -> URL? {
        let added = new.hasPrefix(old) ? new.dropFirst(old.count) : new.hasSuffix(old) ? new.dropLast(old.count) : ""
        let path = added.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = path.hasPrefix("/") ? URL(filePath: path) : path.hasPrefix("file://") ? URL(string: path) : nil,
              UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    public static func png(_ image: CGImage) -> Data? { NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) }
}
