import Foundation

public enum StatusFilter: String, CaseIterable, Sendable, Identifiable {
    case any, reviewed, notReviewed, yours
    public var id: String { rawValue }
    public var title: Bilingual {
        switch self {
        case .any: Bilingual("எல்லாம்", "All words")
        case .reviewed: Bilingual("ஒப்புதல் பெற்றவை", "Approved only")
        case .notReviewed: Bilingual("சரிபார்க்கப்படாதவை", "Not reviewed yet")
        case .yours: Bilingual("சேர்த்தவை", "Added by people here")
        }
    }
}

public struct WordFilter: Hashable, Sendable {
    public var text = ""
    public var kinds: Set<WordKind> = []
    public var group: String?
    public var subject: String?
    public var gender: Gender?
    public var label: WordLabel?
    public var status: StatusFilter = .any
    public var withPicture = false
    public init(text: String = "", kinds: Set<WordKind> = [], group: String? = nil, withPicture: Bool = false) {
        self.text = text; self.kinds = kinds; self.group = group; self.withPicture = withPicture
    }
}

public struct SearchResult: Sendable {
    public var words: [Word] = []
    public var total = 0
    /// Words left out because they are marked insulting.
    public var hidden = 0
    public init() {}
}

/// All the words: the built-in dictionary (read only) plus everything people add or review on this Mac.
public final class Library: @unchecked Sendable {
    let db: SQLite
    public let folder: URL
    public let subjects: [Subject]

    static let schema = """
    CREATE TABLE IF NOT EXISTS profile(id INTEGER PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL, grp TEXT, qualification TEXT,
      pin_salt BLOB, pin_check BLOB, public_key BLOB, sealed_key BLOB, signature BLOB, created REAL, removed INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE IF NOT EXISTS word(id INTEGER PRIMARY KEY, base_uid TEXT UNIQUE, kind TEXT NOT NULL, tamil TEXT NOT NULL, also TEXT,
      english TEXT, meanings TEXT, explanation TEXT, roman TEXT, pos TEXT, gender TEXT, subjects TEXT, scientific TEXT, labels TEXT,
      country TEXT, region TEXT, locality TEXT, religion TEXT, community TEXT, note TEXT, standard_key TEXT, standard_tamil TEXT,
      insulting INTEGER NOT NULL DEFAULT 0, show_insulting INTEGER NOT NULL DEFAULT 0, picture TEXT, source TEXT, page TEXT,
      status TEXT NOT NULL, grp TEXT, added_by TEXT, created REAL, updated REAL);
    CREATE INDEX IF NOT EXISTS word_status ON word(status);
    CREATE INDEX IF NOT EXISTS word_standard ON word(standard_key);
    CREATE TABLE IF NOT EXISTS review(id INTEGER PRIMARY KEY, word_id INTEGER NOT NULL REFERENCES word(id) ON DELETE CASCADE,
      who TEXT, action TEXT NOT NULL, note TEXT, at REAL NOT NULL);
    CREATE TABLE IF NOT EXISTS certificate(id INTEGER PRIMARY KEY, number TEXT NOT NULL UNIQUE, profile_id INTEGER, expert TEXT,
      qualification TEXT, grp TEXT, at REAL, words INTEGER, code TEXT, file TEXT);
    CREATE TABLE IF NOT EXISTS approval(id INTEGER PRIMARY KEY, word_id INTEGER NOT NULL REFERENCES word(id) ON DELETE CASCADE,
      certificate_id INTEGER NOT NULL REFERENCES certificate(id), payload TEXT NOT NULL, signature BLOB NOT NULL, public_key BLOB NOT NULL,
      at REAL, current INTEGER NOT NULL DEFAULT 1);
    CREATE TABLE IF NOT EXISTS media(id INTEGER PRIMARY KEY, word_key TEXT NOT NULL, type TEXT NOT NULL, file TEXT NOT NULL,
      credit TEXT, added_by TEXT, at REAL);
    CREATE INDEX IF NOT EXISTS media_word ON media(word_key);
    CREATE TABLE IF NOT EXISTS setting(key TEXT PRIMARY KEY, value TEXT);
    """

    /// - Parameters:
    ///   - dictionary: the read-only word database that comes with the app.
    ///   - folder: where your own words, media and certificates are kept.
    public init(dictionary: URL, folder: URL) throws {
        guard FileManager.default.fileExists(atPath: dictionary.path) else {
            throw AppError.missing("The word database is missing. Run ./setup.sh in the project folder to build it.")
        }
        self.folder = folder
        for name in ["Media", "Certificates", "Pictures"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
        db = try SQLite(path: folder.appending(path: "your-words.sqlite").path)
        try db.exec("PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON;")
        try db.exec(Self.schema)
        let address = dictionary.absoluteString.replacingOccurrences(of: "'", with: "''")
        try db.exec("ATTACH DATABASE '\(address)?immutable=1' AS base")
        subjects = try db.rows("SELECT * FROM base.subject ORDER BY position").map {
            Subject(key: $0.string("key"), title: Bilingual($0.string("tamil"), $0.string("english")), group: $0.string("grp"), count: Int($0.int("count")))
        }
    }

    // MARK: Reading rows

    private static func list(_ json: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }

    static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private func shared(_ row: SQLRow) -> Word {
        var w = Word()
        w.kind = WordKind(rawValue: row.string("kind")) ?? .other
        w.tamil = row.string("tamil"); w.also = row.string("also"); w.english = row.string("english")
        w.meanings = Self.list(row.string("meanings"))
        if w.meanings.isEmpty, !w.english.isEmpty { w.meanings = [w.english] }
        w.explanation = row.string("explanation"); w.roman = row.string("roman"); w.pos = row.string("pos")
        w.gender = Gender(rawValue: row.string("gender")) ?? .none
        w.subjects = row.string("subjects").split(separator: ",").map(String.init)
        w.scientific = row.string("scientific")
        let labels = (try? JSONDecoder().decode([[String]].self, from: Data(row.string("labels").utf8))) ?? []
        w.labels = labels.compactMap { $0.count == 2 ? WordLabel(type: $0[0], value: $0[1]) : nil }
        w.insulting = row.bool("insulting"); w.picture = row.string("picture")
        w.source = row.string("source"); w.page = row.string("page")
        return w
    }

    func baseWord(_ row: SQLRow) -> Word {
        var w = shared(row)
        w.key = row.string("uid"); w.baseUID = w.key; w.status = .unreviewed
        return w
    }

    private func ownWord(_ row: SQLRow) -> Word {
        var w = shared(row)
        w.userID = row.int("id")
        let uid = row.string("base_uid")
        w.baseUID = uid.isEmpty ? nil : uid
        w.key = uid.isEmpty ? "u\(row.int("id"))" : uid
        w.country = row.string("country"); w.region = row.string("region"); w.locality = row.string("locality")
        w.religion = row.string("religion"); w.community = row.string("community"); w.note = row.string("note")
        w.standardKey = row.string("standard_key"); w.standardTamil = row.string("standard_tamil")
        w.showInsulting = row.bool("show_insulting")
        w.status = WordStatus(rawValue: row.string("status")) ?? .waiting
        w.group = ExpertGroup(rawValue: row.string("grp")); w.addedBy = row.string("added_by")
        return w
    }

    // MARK: Search

    func tier(_ w: Word, _ text: String) -> Int {
        let q = text.lowercased()
        if w.allTamil.contains(text) || w.english.lowercased() == q || w.meanings.contains(where: { TamilText.keys($0).contains(q) }) { return 0 }
        return w.tamil.hasPrefix(text) || w.english.lowercased().hasPrefix(q) ? 1 : 2
    }

    public func search(_ filter: WordFilter, limit: Int = 200) throws -> SearchResult {
        let text = TamilText.tidy(filter.text)
        let tokens = TamilText.words(in: text).prefix(12)  // enough for any entry; a whole page of text would take minutes
        var result = SearchResult()
        if !text.isEmpty && tokens.isEmpty { return result }

        var from = "base.entry e", wheres: [String] = [], args: [SQLBindable?] = []
        if !text.isEmpty {
            let columns = TamilText.hasTamil(text) ? "{tamil also}" : "{english roman}"
            let match = tokens.map { "\"\($0.replacingOccurrences(of: "\"", with: ""))\"*" }.joined(separator: " AND ")
            from = "base.entry_fts f JOIN base.entry e ON e.id = f.rowid"
            wheres.append("entry_fts MATCH ?"); args.append("\(columns) : (\(match))")
        }
        if !filter.kinds.isEmpty {
            wheres.append("e.kind IN (\(filter.kinds.map { "'\($0.rawValue)'" }.sorted().joined(separator: ",")))")
        }
        let keys = filter.subject.map { [$0] } ?? filter.group.map { g in subjects.filter { $0.group == g }.map(\.key) }
        if let keys {
            wheres.append("e.id IN (SELECT entry_id FROM base.entry_subject WHERE subject IN (\(keys.map { _ in "?" }.joined(separator: ","))))")
            args += keys
        }
        if let g = filter.gender {
            if g == .none { wheres.append("e.gender IS NULL") } else { wheres.append("e.gender IN (?, 'both')"); args.append(g.rawValue) }
        }
        if let l = filter.label {
            wheres.append("e.id IN (SELECT entry_id FROM base.entry_label WHERE type = ? AND value = ?)"); args += [l.type, l.value]
        }
        if filter.withPicture { wheres.append("e.picture IS NOT NULL") }
        wheres.append("e.uid NOT IN (SELECT base_uid FROM word WHERE base_uid IS NOT NULL)")

        if filter.status == .any || filter.status == .notReviewed {
            let condition = wheres.joined(separator: " AND ")
            result.total = try db.count("SELECT count(*) FROM \(from) WHERE \(condition) AND e.insulting = 0", args)
            if !text.isEmpty { result.hidden = try db.count("SELECT count(*) FROM \(from) WHERE \(condition) AND e.insulting = 1", args) }
            var order = keys != nil ? "e.english COLLATE NOCASE, e.rank" : "e.rank, e.common DESC, e.tamil"
            var orderArgs: [SQLBindable?] = []
            if !text.isEmpty {
                order = """
                CASE WHEN e.tamil = ? OR e.english = ? COLLATE NOCASE OR instr(e.keys, ?) > 0 THEN 0
                     WHEN e.tamil LIKE ? OR e.english LIKE ? THEN 1 ELSE 2 END, e.rank,
                     CASE WHEN instr(e.usual, ?) > 0 THEN 0 WHEN instr(e.keys, ?) = 1 THEN 1 ELSE 2 END, e.common DESC, length(e.english), length(e.tamil), e.tamil
                """
                let key = "|\(text.lowercased())|"
                orderArgs = [text, text, key, text + "%", text + "%", key, key]
            }
            let rows = try db.rows("SELECT e.* FROM \(from) WHERE \(condition) AND e.insulting = 0 ORDER BY \(order) LIMIT \(limit)", args + orderArgs)
            result.words = rows.map(baseWord)
            // A typed verb form such as வந்தான் finds its verb, வா.
            if TamilText.hasTamil(text), filter.kinds.isEmpty || filter.kinds.contains(.verb), keys == nil, filter.label == nil, !filter.withPicture {
                let verbs = try db.rows("""
                    SELECT e.*, v.tense AS form_tense, v.person AS form_person, v.form AS form_text FROM base.form v JOIN base.entry e ON e.id = v.entry_id
                    WHERE v.form = ? AND e.uid NOT IN (SELECT base_uid FROM word WHERE base_uid IS NOT NULL) GROUP BY e.id LIMIT 12
                    """, [text]).map { row -> Word in
                    var w = baseWord(row)
                    if let t = Tense(rawValue: row.string("form_tense")), let p = Person(rawValue: row.string("form_person")) {
                        w.matched = VerbForm(tense: t, person: p, text: row.string("form_text"))
                    }
                    return w
                }
                let found = Set(verbs.map(\.key))
                result.total += verbs.filter { v in !result.words.contains { $0.key == v.key } }.count
                result.words = verbs + result.words.filter { !found.contains($0.key) }
            }
        }

        let own = try ownWords(matching: filter, text: text, keys: keys)
        result.hidden += own.hidden
        result.total += own.words.count
        if text.isEmpty {
            result.words = own.words + result.words
        } else {
            let ranked = own.words.map { (tier($0, text), 0, $0) } + result.words.map { ($0.matched != nil ? 0 : tier($0, text), 1, $0) }
            result.words = ranked.enumerated().sorted { ($0.element.0, $0.element.1, $0.offset) < ($1.element.0, $1.element.1, $1.offset) }.map(\.element.2)
        }
        return result
    }

    private func ownWords(matching filter: WordFilter, text: String, keys: [String]?) throws -> (words: [Word], hidden: Int) {
        guard filter.status != .notReviewed else { return ([], 0) }
        var sql = "SELECT * FROM word WHERE status != 'rejected'", args: [SQLBindable?] = []
        if !text.isEmpty {
            let safe = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
            sql += " AND (tamil LIKE ? ESCAPE '\\' OR also LIKE ? ESCAPE '\\' OR english LIKE ? ESCAPE '\\' OR roman LIKE ? ESCAPE '\\')"
            args = Array(repeating: "%\(safe)%", count: 4)
        }
        let all = try db.rows(sql + " ORDER BY updated DESC", args).map(ownWord).filter { w in
            (filter.kinds.isEmpty || filter.kinds.contains(w.kind))
                && (keys == nil || !Set(keys!).isDisjoint(with: w.subjects))
                && (filter.gender == nil || w.gender == filter.gender || (w.gender == .both && filter.gender != Gender.none))
                && (filter.label == nil || w.labels.contains(filter.label!) || placeLabels(w).contains(filter.label!))
                && (!filter.withPicture || !w.picture.isEmpty || hasPicture(w.key))
                && (filter.status != .reviewed || w.status == .approved || w.status == .assigned || w.status == .certified)
                && (filter.status != .yours || w.baseUID == nil)
        }
        let visible = all.filter { !$0.insulting || $0.showInsulting }
        return (visible, all.count - visible.count)
    }

    private func placeLabels(_ w: Word) -> [WordLabel] {
        [WordLabel(type: "region", value: w.region), WordLabel(type: "religion", value: w.religion), WordLabel(type: "community", value: w.community)].filter { !$0.value.isEmpty }
    }

    private func hasPicture(_ key: String) -> Bool {
        ((try? db.count("SELECT count(*) FROM media WHERE word_key = ? AND type = 'picture'", [key])) ?? 0) > 0
    }

    // MARK: One word

    public func word(_ key: String) throws -> Word? {
        if key.hasPrefix("u"), let id = Int64(key.dropFirst()) {
            return try db.rows("SELECT * FROM word WHERE id = ?", [id]).first.map(ownWord)
        }
        if let own = try db.rows("SELECT * FROM word WHERE base_uid = ?", [key]).first { return ownWord(own) }
        return try db.rows("SELECT * FROM base.entry WHERE uid = ?", [key]).first.map(baseWord)
    }

    public func forms(of word: Word) throws -> [VerbForm] {
        guard let uid = word.baseUID else { return [] }
        return try db.rows("SELECT tense, person, form FROM base.form WHERE entry_id = (SELECT id FROM base.entry WHERE uid = ?)", [uid]).compactMap { row in
            guard let t = Tense(rawValue: row.string("tense")), let p = Person(rawValue: row.string("person")) else { return nil }
            return VerbForm(tense: t, person: p, text: row.string("form"))
        }
    }

    /// Forms for many verbs at once, for the verb table.
    public func forms(of words: [Word], person: Person) throws -> [String: [Tense: String]] {
        var out: [String: [Tense: String]] = [:]
        let uids = words.compactMap(\.baseUID)
        for start in stride(from: 0, to: uids.count, by: 400) {
            let part = Array(uids[start..<min(start + 400, uids.count)])
            for row in try db.rows("""
                SELECT e.uid AS uid, v.tense AS tense, v.form AS form FROM base.form v JOIN base.entry e ON e.id = v.entry_id
                WHERE v.person = ? AND e.uid IN (\(part.map { _ in "?" }.joined(separator: ",")))
                """, [person.rawValue] + part) {
                if let t = Tense(rawValue: row.string("tense")) { out[row.string("uid"), default: [:]][t] = row.string("form") }
            }
        }
        return out
    }

    public func pair(for tamil: String) throws -> GenderPair? {
        try db.rows("SELECT * FROM base.pair WHERE male = ?1 OR female = ?1 OR (common = ?1 AND common != '') LIMIT 1", [tamil]).first.map(Self.pair)
    }

    public func pairs() throws -> [GenderPair] { try db.rows("SELECT * FROM base.pair").map(Self.pair) }

    private static func pair(_ r: SQLRow) -> GenderPair {
        GenderPair(kind: WordKind(rawValue: r.string("kind")) ?? .other, english: r.string("english"), common: r.string("common"),
                   male: r.string("male"), maleEnglish: r.string("male_english"), female: r.string("female"), femaleEnglish: r.string("female_english"))
    }

    public func recordings(for tamil: String) throws -> [Recording] {
        try db.rows("SELECT * FROM base.recording WHERE tamil = ? LIMIT 6", [tamil]).map {
            Recording(file: $0.string("file"), speaker: $0.string("speaker"), licence: $0.string("licence"), licenceURL: $0.string("licence_url"))
        }
    }

    public func credit(for file: String) throws -> PictureCredit? {
        try db.rows("SELECT * FROM base.picture WHERE file = ?", [file]).first.map {
            PictureCredit(file: file, artist: $0.string("artist"), licence: $0.string("licence"), licenceURL: $0.string("licence_url"), width: Int($0.int("width")))
        }
    }

    public func regionalVersions(of word: Word) throws -> [Word] {
        try db.rows("SELECT * FROM word WHERE standard_key = ? AND status != 'rejected' AND (insulting = 0 OR show_insulting = 1) ORDER BY region", [word.key]).map(ownWord)
    }

    public func notes(for word: Word) throws -> [ReviewNote] {
        guard let id = word.userID else { return [] }
        return try db.rows("SELECT * FROM review WHERE word_id = ? ORDER BY at DESC, id DESC", [id]).map {
            ReviewNote(id: $0.int("id"), who: $0.string("who"), action: $0.string("action"), note: $0.string("note"), at: Date(timeIntervalSince1970: $0.double("at")))
        }
    }

    /// Dictionary entries an author can match a word to: same Tamil, or same English meaning, ideally with a scientific name.
    public func suggestions(for word: Word) throws -> [Word] {
        let english = word.english.lowercased().split(whereSeparator: { ";,".contains($0) }).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return try db.rows("""
            SELECT * FROM base.entry e WHERE e.uid != ? AND e.kind IN ('animal','plant','other','term') AND
              (e.tamil = ? OR (? != '' AND (e.english = ? COLLATE NOCASE OR instr(e.keys, ?) > 0)))
            ORDER BY e.scientific IS NULL, e.tamil != ?, e.rank LIMIT 12
            """, [word.baseUID ?? "", word.tamil, english, english, "|\(english)|", word.tamil]).map(baseWord)
    }

    /// Region, religion and community names already in use, for filters and suggestions.
    public func labels(_ type: String) throws -> [String] {
        let column = ["region": "region", "religion": "religion", "community": "community", "country": "country", "locality": "locality"][type] ?? "region"
        var values = try db.rows("SELECT value, count(*) AS n FROM base.entry_label WHERE type = ? GROUP BY value ORDER BY n DESC", [type]).map { $0.string("value") }
        for own in try db.rows("SELECT DISTINCT \(column) AS value FROM word WHERE \(column) != '' ORDER BY 1").map({ $0.string("value") }) where !values.contains(own) { values.append(own) }
        return values
    }

    public func count(_ statuses: [WordStatus], group: ExpertGroup? = nil) -> Int {
        let list = statuses.map { "'\($0.rawValue)'" }.joined(separator: ",")
        let sql = "SELECT count(*) FROM word WHERE status IN (\(list))" + (group == nil ? "" : " AND grp = ?")
        return (try? db.count(sql, group.map { [$0.rawValue] } ?? [])) ?? 0
    }

    // MARK: Settings

    public func setting(_ key: String) -> String? { try? db.rows("SELECT value FROM setting WHERE key = ?", [key]).first?.string("value") }
    public func set(_ key: String, _ value: String) { _ = try? db.rows("INSERT INTO setting VALUES(?1, ?2) ON CONFLICT(key) DO UPDATE SET value = ?2", [key, value]) }

    // MARK: Saving

    /// Writes the word's content. Status and review history are handled by the review steps.
    @discardableResult
    func store(_ w: Word, status: WordStatus, now: Date = .now) throws -> Int64 {
        let labels = Self.json(w.labels.map { [$0.type, $0.value] })
        let values: [SQLBindable?] = [
            w.kind.rawValue, w.tamil, w.also, w.english, Self.json(w.meanings), w.explanation, w.roman, w.pos, w.gender.rawValue, w.subjects.joined(separator: ","),
            w.scientific, labels, w.country, w.region, w.locality, w.religion, w.community, w.note, w.standardKey, w.standardTamil,
            w.insulting, w.showInsulting, w.picture, w.source, w.page, status.rawValue, w.group?.rawValue, now.timeIntervalSince1970,
        ]
        let columns = ["kind", "tamil", "also", "english", "meanings", "explanation", "roman", "pos", "gender", "subjects", "scientific", "labels", "country", "region",
                       "locality", "religion", "community", "note", "standard_key", "standard_tamil", "insulting", "show_insulting", "picture", "source", "page", "status", "grp", "updated"]
        if let id = w.userID {
            try db.rows("UPDATE word SET \(columns.map { $0 + " = ?" }.joined(separator: ", ")) WHERE id = ?", values + [id])
            return id
        }
        return try db.insert("INSERT INTO word(\(columns.joined(separator: ", ")), base_uid, added_by, created) VALUES(\(Array(repeating: "?", count: columns.count + 3).joined(separator: ", ")))",
                             values + [w.baseUID, w.addedBy, now.timeIntervalSince1970])
    }

    func record(_ id: Int64, _ profile: Profile, _ action: String, _ note: String = "", at: Date = .now) throws {
        try db.insert("INSERT INTO review(word_id, who, action, note, at) VALUES(?,?,?,?,?)", [id, profile.name, action, note, at.timeIntervalSince1970])
    }

    func own(where condition: String, _ args: [SQLBindable?] = []) throws -> [Word] {
        try db.rows("SELECT * FROM word WHERE \(condition)", args).map(ownWord)
    }
}
