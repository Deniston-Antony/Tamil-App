import CryptoKit
import Foundation

/// Pictures and recordings from Wikimedia Commons. They are fetched when you look at them, then kept on this Mac.
public enum Commons {
    /// Wikimedia only serves pictures in certain widths. These two are among them.
    public enum Size: Int, Sendable { case small = 500, large = 960 }

    static func title(_ file: String) -> String {
        let name = file.replacingOccurrences(of: " ", with: "_")
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    static func escape(_ name: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#;+&=")
        return name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
    }

    public static func page(for file: String) -> URL? { URL(string: "https://commons.wikimedia.org/wiki/File:" + escape(title(file))) }

    /// Commons keeps each file in a folder named after the MD5 of its title.
    public static func address(for file: String, width: Int = 0, size: Size? = nil) -> URL? {
        let name = title(file)
        let hash = Insecure.MD5.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
        let folder = "\(hash.prefix(1))/\(hash.prefix(2))", root = "https://upload.wikimedia.org/wikipedia/commons/"
        guard let size, width > size.rawValue else { return URL(string: root + "\(folder)/\(escape(name))") }
        return URL(string: root + "thumb/\(folder)/\(escape(name))/\(size.rawValue)px-\(escape(name))" + (name.lowercased().hasSuffix(".webp") ? ".png" : ""))
    }

    static func cached(_ url: URL, in folder: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: name + "." + url.pathExtension.lowercased())
    }

    public static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpMaximumConnectionsPerHost = 2
        c.timeoutIntervalForRequest = 25
        c.httpAdditionalHeaders = ["User-Agent": "TamilWordViewer/1.0 (macOS)"]
        return URLSession(configuration: c)
    }()

    private static let line = PictureLine()
    /// Whether pictures are still on their way.
    public static var isBusy: Bool { get async { await line.isBusy } }

    /// The copy on this Mac, if there is one.
    public static func local(_ url: URL, in folder: URL) -> URL? {
        let file = cached(url, in: folder)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// Returns the copy on this Mac, downloading it the first time. When Wikimedia asks for a break, it waits and tries again until the task is cancelled.
    public static func fetch(_ url: URL, into folder: URL, first: Bool = false, using session: URLSession = session) async throws -> URL {
        for _ in 0..<30 {
            if let file = local(url, in: folder) { return file }
            try await line.enter(first: first)
            let answer: (data: Data, response: URLResponse)
            do { answer = try await session.data(from: url) } catch { await line.leave(); throw error }
            let http = answer.response as? HTTPURLResponse
            if http?.statusCode == 429 || http?.statusCode == 503 {
                await line.leave(pause: min(60, (Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 10) + 1))
                continue
            }
            await line.leave()
            guard http?.statusCode == 200, !answer.data.isEmpty else { break }
            let file = cached(url, in: folder)
            try answer.data.write(to: file, options: .atomic)
            return file
        }
        throw AppError.problem("Wikimedia Commons did not send the file. Try again in a moment.")
    }
}

/// Wikimedia lets a program fetch only a few new pictures at a time. Requests wait here in order, and the word that is open goes first.
actor PictureLine {
    private var waiting: [(id: Int, go: CheckedContinuation<Void, Error>)] = [], busy = 0, last = 0, paused = false
    var isBusy: Bool { busy > 0 || !waiting.isEmpty }

    func enter(first: Bool) async throws {
        last += 1
        let id = last
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (go: CheckedContinuation<Void, Error>) in
                if Task.isCancelled { go.resume(throwing: CancellationError()); return }
                waiting.insert((id, go), at: first ? 0 : waiting.count)
                advance()
            }
        } onCancel: { Task { await self.drop(id) } }
    }

    func leave(pause: Double? = nil) {
        busy -= 1
        if let pause, !paused {
            paused = true
            Task { try? await Task.sleep(for: .seconds(pause)); self.resume() }
        }
        advance()
    }

    private func resume() { paused = false; advance() }

    private func drop(_ id: Int) {
        if let i = waiting.firstIndex(where: { $0.id == id }) { waiting.remove(at: i).go.resume(throwing: CancellationError()) }
    }

    private func advance() {
        while busy < 2, !paused, !waiting.isEmpty { busy += 1; waiting.removeFirst().go.resume() }
    }
}

/// Checks a scientific name with GBIF, the Global Biodiversity Information Facility.
public struct SpeciesName: Hashable, Sendable {
    public let name: String, rank: String, status: String, kingdom: String, family: String, confidence: Int, exact: Bool, page: URL?

    private struct Reply: Decodable {
        let usageKey: Int?, scientificName, rank, status, kingdom, family, matchType: String?, confidence: Int?
    }

    static func decode(_ data: Data) throws -> SpeciesName? {
        let r = try JSONDecoder().decode(Reply.self, from: data)
        guard let key = r.usageKey, let name = r.scientificName, r.matchType != "NONE" else { return nil }
        return SpeciesName(name: name, rank: r.rank?.lowercased() ?? "", status: r.status?.lowercased() ?? "", kingdom: r.kingdom ?? "", family: r.family ?? "",
                           confidence: r.confidence ?? 0, exact: r.matchType == "EXACT", page: URL(string: "https://www.gbif.org/species/\(key)"))
    }

    public static func look(up name: String) async throws -> SpeciesName? {
        var c = URLComponents(string: "https://api.gbif.org/v1/species/match")!
        c.queryItems = [URLQueryItem(name: "name", value: name)]
        var request = URLRequest(url: c.url!, timeoutInterval: 20)
        request.setValue("TamilWordViewer/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppError.problem("GBIF did not answer. Try again in a moment.") }
        return try decode(data)
    }
}
