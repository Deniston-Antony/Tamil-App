import Foundation
import Vision

public enum Direction: String, CaseIterable, Sendable, Identifiable {
    case toTamil = "ta", toEnglish = "en"
    public var id: String { rawValue }
    public var title: Bilingual {
        self == .toTamil ? Bilingual("ஆங்கிலம் → தமிழ்", "English to Tamil") : Bilingual("தமிழ் → ஆங்கிலம்", "Tamil to English")
    }
    /// The direction that fits a text: Tamil letters mean it should go to English.
    public static func suited(to text: String) -> Direction? {
        TamilText.hasTamil(text) ? .toEnglish : TamilText.hasLatin(text) ? .toTamil : nil
    }
}

/// Talks to Tools/helper.py, which runs IndicTrans2 and Tesseract on this Mac.
/// The helper starts when it is first needed and stops after two quiet minutes, so it does not hold memory.
public actor Translator {
    public static let idleLimit: Duration = .seconds(120)

    private let python: URL, script: URL, models: URL
    private var process: Process?, input: FileHandle?
    private var waiting: [Int: CheckedContinuation<String, Error>] = [:]
    private var buffer = Data(), next = 0, idle: Task<Void, Never>?

    /// - Parameter folder: the Translator folder that setup.sh fills.
    public init(folder: URL, script: URL) {
        python = folder.appending(path: "venv/bin/python3"); models = folder.appending(path: "models"); self.script = script
    }

    nonisolated public var isInstalled: Bool {
        [python, script, models.appending(path: "en-ta/model.bin"), models.appending(path: "ta-en/model.bin"), models.appending(path: "tam.traineddata")]
            .allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    public var isRunning: Bool { process?.isRunning ?? false }

    public func translate(_ text: String, _ direction: Direction) async throws -> String {
        try await ask(["do": "translate", "to": direction.rawValue, "text": TamilText.clean(text)])
    }

    /// Reads Tamil text in a picture. English pictures go through `ImageText.english`, which macOS does itself.
    public func readTamil(_ image: URL) async throws -> String {
        // macOS opens every picture format, including iPhone photos, and turns the picture the right way up.
        let copy = FileManager.default.temporaryDirectory.appending(path: "tamil-read-\(UUID().uuidString).jpg")
        try Pictures.shrink(image, side: 3000).write(to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        return TamilText.joinLines(try await ask(["do": "read", "image": copy.path]))
    }

    public func stop() {
        idle?.cancel(); idle = nil
        process?.terminationHandler = nil
        try? input?.close()
        if process?.isRunning == true { process?.terminate() }
        finished(AppError.problem("The translator was stopped."))
    }

    private func ask(_ request: [String: String]) async throws -> String {
        guard isInstalled else { throw AppError.missing("மொழிபெயர்ப்பி நிறுவப்படவில்லை. The translator is not installed yet. Run ./setup.sh in the project folder.") }
        try start()
        idle?.cancel()
        next += 1
        let id = next
        var line = try JSONSerialization.data(withJSONObject: request.merging(["id": String(id)]) { a, _ in a })
        line.append(0x0A)
        defer { if waiting.isEmpty { rest() } }
        return try await withCheckedThrowingContinuation { c in
            waiting[id] = c
            do { try input?.write(contentsOf: line) } catch { waiting.removeValue(forKey: id)?.resume(throwing: error) }
        }
    }

    private func rest() {
        idle = Task { [weak self] in
            try? await Task.sleep(for: Translator.idleLimit)
            if !Task.isCancelled { await self?.stop() }
        }
    }

    private func start() throws {
        if process?.isRunning == true { return }
        let p = Process(), stdin = Pipe(), stdout = Pipe()
        p.executableURL = python
        p.arguments = ["-I", script.path, models.path]
        p.standardInput = stdin; p.standardOutput = stdout; p.standardError = FileHandle.nullDevice
        let (pieces, feed) = AsyncStream<Data>.makeStream()
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; feed.finish() } else { feed.yield(data) }
        }
        Task { [weak self] in for await data in pieces { await self?.received(data) } }  // one reader keeps the pieces of a long reply in order
        p.terminationHandler = { [weak self] _ in Task { await self?.finished(AppError.problem("The translator stopped unexpectedly. Please try again.")) } }
        buffer = Data()
        try p.run()
        process = p; input = stdin.fileHandleForWriting
    }

    private func received(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            buffer.removeSubrange(buffer.startIndex...end)
            guard let reply = try? JSONSerialization.jsonObject(with: line) as? [String: String], let id = reply["id"].flatMap(Int.init),
                  let c = waiting.removeValue(forKey: id) else { continue }
            if let text = reply["text"] { c.resume(returning: text) } else { c.resume(throwing: AppError.problem(reply["error"] ?? "The translator could not do that.")) }
        }
    }

    private func finished(_ error: Error) {
        process = nil; input = nil
        let all = waiting.values
        waiting = [:]
        all.forEach { $0.resume(throwing: error) }
    }
}

public enum ImageText {
    /// Reads English text with the text recognition built into macOS.
    public static func english(in image: URL) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier: "en-US")]
        request.usesLanguageCorrection = true
        let lines = try await request.perform(on: image).compactMap { $0.topCandidates(1).first?.string }
        return TamilText.joinLines(lines.joined(separator: "\n"))
    }
}

/// A technical term found inside a text, so a translation can be checked against the dictionary.
public struct FoundTerm: Hashable, Sendable, Identifiable {
    public let text: String, words: [Word]
    public var id: String { text }
}

extension Library {
    private static let everyday: Set<String> = Set("""
        a about after again all also an and any are as at be because been before being between both but by can could did do does down each even every few first for from get give
        go good had has have he her here him his how i if in into is it its just keep know last less like long made make many may me more most much must my near new no not now of off
        old on once one only or other our out over own part people place put right said same see she should small so some still such take than that the their them then there these they
        thing this those through time to too two under until up us use used very was way we well went were what when where which while who will with work would year you your is are check
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Finds engineering, medical and science terms in a text, longest first.
    public func terms(in text: String, limit: Int = 14) throws -> [FoundTerm] {
        let words = TamilText.words(in: text).prefix(400).map { $0.lowercased() }
        let tamil = TamilText.hasTamil(text)
        var candidates: [String: String] = [:], order: [String] = []
        for length in stride(from: 4, through: 1, by: -1) where words.count >= length {
            for start in 0...(words.count - length) {
                let slice = words[start..<start + length], phrase = slice.joined(separator: " ")
                if length == 1 && (phrase.count < 4 || Self.everyday.contains(phrase)) { continue }
                if Self.everyday.contains(slice.first!) || Self.everyday.contains(slice.last!) { continue }
                var forms = [phrase]
                if !tamil {
                    if phrase.hasSuffix("ies") { forms.append(phrase.dropLast(3) + "y") } else if phrase.hasSuffix("s"), !phrase.hasSuffix("ss") { forms.append(String(phrase.dropLast())) }
                    if phrase.hasSuffix("es") { forms.append(String(phrase.dropLast(2))) }
                }
                for f in forms where candidates[f] == nil { candidates[f] = phrase; order.append(f) }
            }
        }
        var found: [String: [Word]] = [:]
        for start in stride(from: 0, to: order.count, by: 300) {
            let part = Array(order[start..<min(start + 300, order.count)]), marks = part.map { _ in "?" }.joined(separator: ",")
            let column = tamil ? "e.tamil" : "e.english COLLATE NOCASE"
            for row in try db.rows("SELECT e.* FROM base.entry e WHERE \(column) IN (\(marks)) AND e.kind = 'term' ORDER BY e.rank, e.explanation IS NULL LIMIT 900", part) {
                let w = baseWord(row)
                if let phrase = candidates[(tamil ? w.tamil : w.english).lowercased()] { found[phrase, default: []].append(w) }
            }
        }
        // A longer term hides the shorter ones inside it: "heart rate" makes "heart" unnecessary.
        var result: [FoundTerm] = []
        for phrase in order.compactMap({ candidates[$0] }) where found[phrase] != nil && !result.contains(where: { $0.text == phrase || (" " + $0.text + " ").contains(" " + phrase + " ") }) {
            var seen: Set<String> = []
            result.append(FoundTerm(text: phrase, words: Array(found[phrase]!.filter { seen.insert(tamil ? $0.english.lowercased() : $0.tamil).inserted }.prefix(4))))
        }
        return Array(result.sorted { ($0.text.split(separator: " ").count, $0.text.count) > ($1.text.split(separator: " ").count, $1.text.count) }.prefix(limit))
    }

    /// Exact dictionary answers for one word or a short phrase. Used before the translator, which is weak on single words.
    public func lookUp(_ text: String, limit: Int = 12) throws -> [Word] {
        let text = TamilText.tidy(text)
        return try search(WordFilter(text: text), limit: 60).words.filter { $0.matched != nil || tier($0, text) == 0 }.prefix(limit).map { $0 }
    }
}
