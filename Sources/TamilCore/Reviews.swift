import CryptoKit
import Foundation

public enum CertificateCheck: Hashable, Sendable {
    case none
    case valid(number: String, expert: String, qualification: String, at: Date)
    /// The word no longer matches what the expert signed.
    case changed(number: String)
}

// MARK: - People

extension Library {
    private static func profile(_ r: SQLRow) -> Profile {
        Profile(id: r.int("id"), name: r.string("name"), role: Role(rawValue: r.string("role")) ?? .contributor, group: ExpertGroup(rawValue: r.string("grp")),
                qualification: r.string("qualification"), hasPIN: r.data("pin_check") != nil, publicKey: r.data("public_key"), signature: r.data("signature"))
    }

    public func profiles() throws -> [Profile] { try db.rows("SELECT * FROM profile WHERE removed = 0 ORDER BY id").map(Self.profile) }

    @discardableResult
    public func addProfile(name: String, role: Role, group: ExpertGroup? = nil, qualification: String = "", pin: String = "", signature: Data? = nil) throws -> Profile {
        let name = TamilText.tidy(name), qualification = TamilText.tidy(qualification)
        guard !name.isEmpty else { throw AppError.missing("பெயரை எழுதுங்கள். Please enter a name.") }
        if role == .expert {
            guard group != nil else { throw AppError.missing("துறையைத் தேர்ந்தெடுங்கள். Please choose the expert's field.") }
            guard !qualification.isEmpty else { throw AppError.missing("தகுதியை எழுதுங்கள். Please enter the expert's qualification.") }
            guard pin.count >= Signing.shortestPIN else { throw AppError.missing("குறைந்தது \(Signing.shortestPIN) எழுத்து PIN தேவை. Experts sign with a PIN of at least \(Signing.shortestPIN) characters.") }
        }
        var salt: Data?, check: Data?, publicKey: Data?, sealed: Data?
        if !pin.isEmpty {
            guard pin.count >= Signing.shortestPIN else { throw AppError.missing("PIN குறைந்தது \(Signing.shortestPIN) எழுத்து இருக்க வேண்டும். A PIN needs at least \(Signing.shortestPIN) characters.") }
            let s = Signing.newSalt(), key = try Signing.key(from: pin, salt: s)
            salt = s; check = Signing.check(key)
            if role == .expert {
                let signing = Curve25519.Signing.PrivateKey()
                publicKey = signing.publicKey.rawRepresentation
                sealed = try Signing.seal(signing, with: key)
            }
        }
        let id = try db.insert("INSERT INTO profile(name, role, grp, qualification, pin_salt, pin_check, public_key, sealed_key, signature, created) VALUES(?,?,?,?,?,?,?,?,?,?)",
                               [name, role.rawValue, role == .expert ? group?.rawValue : nil, qualification, salt, check, publicKey, sealed, signature, Date.now.timeIntervalSince1970])
        return try db.rows("SELECT * FROM profile WHERE id = ?", [id]).map(Self.profile)[0]
    }

    /// Hides the profile. Its past reviews and certificates stay.
    public func removeProfile(_ profile: Profile) throws { try db.rows("UPDATE profile SET removed = 1 WHERE id = ?", [profile.id]) }

    /// Who the app opens with: the last person who used it, or else the first one. Never someone with a PIN, because nobody has typed it yet.
    public func profileToOpen(last: Int64? = nil) throws -> Profile? {
        let open = try profiles().filter { !$0.hasPIN }
        return open.first { $0.id == last } ?? open.first
    }

    /// The picture of a signature is printed on certificates, so changing it needs the PIN.
    public func setSignature(_ png: Data?, for profile: Profile, pin: String) throws {
        guard try isRight(pin: pin, for: profile) else { throw AppError.wrongPIN }
        try db.rows("UPDATE profile SET signature = ? WHERE id = ?", [png, profile.id])
    }

    public func isRight(pin: String, for profile: Profile) throws -> Bool {
        guard let row = try db.rows("SELECT pin_salt, pin_check FROM profile WHERE id = ?", [profile.id]).first else { return false }
        return try row.data("pin_check") == nil || key(row, pin: pin) != nil
    }

    /// The key made from a PIN, or nil if the PIN is wrong. Profiles made with version 1.0 used fewer rounds.
    private func key(_ row: SQLRow, pin: String) throws -> SymmetricKey? {
        guard let salt = row.data("pin_salt"), let check = row.data("pin_check") else { return nil }
        for rounds in [Signing.rounds, Signing.oldRounds] {
            let key = try Signing.key(from: pin, salt: salt, rounds: rounds)
            if Signing.check(key) == check { return key }
        }
        return nil
    }

    private func signingKey(_ profile: Profile, pin: String) throws -> Curve25519.Signing.PrivateKey {
        guard let row = try db.rows("SELECT pin_salt, pin_check, sealed_key FROM profile WHERE id = ? AND removed = 0", [profile.id]).first,
              let sealed = row.data("sealed_key") else { throw AppError.notAllowed("Only an expert profile can sign.") }
        guard let key = try key(row, pin: pin) else { throw AppError.wrongPIN }
        return try Signing.open(sealed, with: key)
    }
}

// MARK: - Adding and reviewing words

extension Library {
    private func validate(_ word: inout Word) throws {
        word.tamil = TamilText.tidy(word.tamil); word.also = TamilText.tidy(word.also); word.english = TamilText.tidy(word.english)
        word.explanation = TamilText.clean(word.explanation).trimmingCharacters(in: .whitespacesAndNewlines)
        word.scientific = TamilText.tidy(word.scientific)
        for path in [\Word.country, \.region, \.locality, \.religion, \.community, \.note] as [WritableKeyPath<Word, String>] { word[keyPath: path] = TamilText.tidy(word[keyPath: path]) }
        guard TamilText.hasTamil(word.tamil) else { throw AppError.missing("சொல்லைத் தமிழில் எழுதுங்கள். Please write the word in Tamil letters.") }
        guard !word.english.isEmpty || !word.explanation.isEmpty else { throw AppError.missing("பொருளை எழுதுங்கள். Please add a meaning in English or Tamil.") }
        // The word page lists the meanings one by one, so they follow the English line when an author corrects it.
        if word.meanings.isEmpty || word.isYours {
            word.meanings = word.english.isEmpty ? [] : [word.english]
        } else if let before = try self.word(word.key), TamilText.tidy(before.english) != word.english {
            word.meanings = word.english.components(separatedBy: "; ").filter { !$0.isEmpty }
        }
    }

    /// Step 2: anyone can add a word. It then waits for an author.
    @discardableResult
    public func add(_ word: Word, by profile: Profile) throws -> Word {
        var w = word
        try validate(&w)
        w.userID = nil; w.baseUID = nil; w.source = "you"; w.addedBy = profile.name; w.group = nil; w.showInsulting = false
        let id = try db.transaction {
            let id = try store(w, status: .waiting)
            try record(id, profile, "added")
            return id
        }
        return try self.word("u\(id)")!
    }

    private func requireAuthor(_ profile: Profile) throws {
        guard profile.role == .author else { throw AppError.notAllowed("ஆசிரியர் மட்டுமே இதைச் செய்யலாம். Only an author can do this.") }
    }

    /// Step 3A: an author approves a word, with any corrections already made to it.
    /// If an expert had certified it and the content changed, that approval is cancelled and the word goes back to the experts.
    @discardableResult
    public func approve(_ word: Word, by profile: Profile, note: String = "") throws -> Word {
        try requireAuthor(profile)
        var w = word
        try validate(&w)
        let before = try self.word(word.key)
        let contentChanged = before.map { $0.signedContent != w.signedContent } ?? true
        let wasWithExperts = before?.status == .certified || before?.status == .assigned
        let id = try db.transaction {
            var status = WordStatus.approved
            if wasWithExperts {
                w.group = before?.group
                status = before?.status == .certified && !contentChanged ? .certified : .assigned
            }
            let id = try store(w, status: status)
            if before?.status == .certified && contentChanged {
                try db.rows("UPDATE approval SET current = 0 WHERE word_id = ?", [id])
                try record(id, profile, "changed after certification", note)
            } else {
                try record(id, profile, contentChanged && before?.userID != nil ? "corrected and approved" : "approved", note)
            }
            return id
        }
        return try self.word(w.baseUID ?? "u\(id)")!
    }

    public func sendBack(_ word: Word, by profile: Profile, note: String) throws {
        let word = try self.word(word.key) ?? word
        guard profile.role == .author || (profile.role == .expert && word.group == profile.group && word.status == .assigned) else {
            throw AppError.notAllowed("இதைத் திருப்பி அனுப்ப உங்களுக்கு அனுமதி இல்லை. This profile cannot send this word back.")
        }
        guard !TamilText.tidy(note).isEmpty else { throw AppError.missing("காரணத்தை எழுதுங்கள். Please say what needs to change.") }
        try decide(word, .sentBack, "sent back", profile, note)
    }

    public func reject(_ word: Word, by profile: Profile, note: String = "") throws {
        try requireAuthor(profile)
        try decide(word, .rejected, "rejected", profile, note)
    }

    private func decide(_ word: Word, _ status: WordStatus, _ action: String, _ profile: Profile, _ note: String) throws {
        try db.transaction {
            let current = try self.word(word.key) ?? word
            let id = try store(current, status: status)
            try db.rows("UPDATE approval SET current = 0 WHERE word_id = ?", [id])
            try record(id, profile, action, TamilText.tidy(note))
        }
    }

    /// Step 3B: an author hands an approved word to a group of experts.
    @discardableResult
    public func assign(_ word: Word, to group: ExpertGroup, by profile: Profile) throws -> Word {
        try requireAuthor(profile)
        guard var current = try self.word(word.key), current.status == .approved || current.status == .assigned else {
            throw AppError.notAllowed("முதலில் சொல்லுக்கு ஒப்புதல் அளியுங்கள். Approve the word before sending it to experts.")
        }
        current.group = group
        try db.transaction {
            let id = try store(current, status: .assigned)
            try record(id, profile, "sent to \(group.title.english.lowercased()) experts")
        }
        return try self.word(word.key)!
    }

    public func authorQueue() throws -> [Word] { try own(where: "status IN ('waiting', 'sentBack') ORDER BY status = 'waiting', updated") }
    public func expertQueue(_ group: ExpertGroup) throws -> [Word] { try own(where: "status = 'assigned' AND grp = ? ORDER BY updated", [group.rawValue]) }
    public func approvedWaitingForGroup() throws -> [Word] { try own(where: "status = 'approved' ORDER BY updated DESC") }
}

// MARK: - Certificates

extension Library {
    struct Payload: Codable { let certificate, expert, qualification, group, date, word: String }

    /// An expert signs one or more words. Each signature covers the exact text of the word.
    @discardableResult
    public func certify(_ words: [Word], by profile: Profile, pin: String, at date: Date = .now) throws -> Certificate {
        guard profile.role == .expert, let group = profile.group, let publicKey = profile.publicKey else { throw AppError.notAllowed("Only an expert profile can sign.") }
        guard !words.isEmpty else { throw AppError.missing("சொற்களைத் தேர்ந்தெடுங்கள். Choose at least one word.") }
        let key = try signingKey(profile, pin: pin)
        let current = try words.map { w -> Word in
            guard let c = try self.word(w.key), c.status == .assigned, c.group == group else {
                throw AppError.notAllowed("“\(w.tamil)” is not waiting for \(group.title.english.lowercased()) experts.")
            }
            return c
        }
        let when = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded())
        let year = Calendar(identifier: .gregorian).component(.year, from: when)
        return try db.transaction {
            let last = try db.count("SELECT coalesce(max(CAST(substr(number, 9) AS INTEGER)), 0) FROM certificate WHERE number LIKE ?", ["TA-\(year)-%"])
            let number = String(format: "TA-%d-%04d", year, last + 1)
            let signed = try current.map { w -> (Word, String, Data) in
                let payload = Self.json(Payload(certificate: number, expert: profile.name, qualification: profile.qualification, group: group.rawValue,
                                                date: when.formatted(.iso8601), word: w.signedContent))
                return (w, payload, try key.signature(for: Data(payload.utf8)))
            }
            let code = Signing.code(for: signed.map(\.2)), file = "\(number).pdf"
            let id = try db.insert("INSERT INTO certificate(number, profile_id, expert, qualification, grp, at, words, code, file) VALUES(?,?,?,?,?,?,?,?,?)",
                                   [number, profile.id, profile.name, profile.qualification, group.rawValue, when.timeIntervalSince1970, current.count, code, file])
            for (w, payload, signature) in signed {
                try db.rows("UPDATE approval SET current = 0 WHERE word_id = ?", [w.userID])
                try db.insert("INSERT INTO approval(word_id, certificate_id, payload, signature, public_key, at) VALUES(?,?,?,?,?,?)",
                              [w.userID, id, payload, signature, publicKey, when.timeIntervalSince1970])
                try db.rows("UPDATE word SET status = 'certified', updated = ? WHERE id = ?", [when.timeIntervalSince1970, w.userID])
                try record(w.userID!, profile, "approved and signed, certificate \(number)", at: when)
            }
            let certificate = Certificate(id: id, number: number, expert: profile.name, qualification: profile.qualification, group: group, at: when,
                                          words: current.count, code: code, file: folder.appending(path: "Certificates/\(file)"))
            try CertificatePDF.data(certificate, words: current, signature: profile.signature).write(to: certificate.file, options: .atomic)
            return certificate
        }
    }

    public func certificates() throws -> [Certificate] {
        try db.rows("SELECT * FROM certificate ORDER BY id DESC").map {
            Certificate(id: $0.int("id"), number: $0.string("number"), expert: $0.string("expert"), qualification: $0.string("qualification"),
                        group: ExpertGroup(rawValue: $0.string("grp")) ?? .science, at: Date(timeIntervalSince1970: $0.double("at")), words: Int($0.int("words")),
                        code: $0.string("code"), file: folder.appending(path: "Certificates/\($0.string("file"))"))
        }
    }

    /// Checks the signature against the word as it is now, so edits made outside the app are caught too.
    public func check(_ word: Word) throws -> CertificateCheck {
        guard let id = word.userID, let row = try db.rows("""
            SELECT a.*, c.number AS number, c.expert AS expert, c.qualification AS qualification, c.grp AS grp, c.at AS signed, p.public_key AS own_key
            FROM approval a JOIN certificate c ON c.id = a.certificate_id JOIN profile p ON p.id = c.profile_id
            WHERE a.word_id = ? ORDER BY a.id DESC LIMIT 1
            """, [id]).first else { return .none }
        let payload = row.string("payload"), number = row.string("number")
        guard row.bool("current"), let signature = row.data("signature"), let publicKey = row.data("public_key"), publicKey == row.data("own_key"),
              Signing.isValid(signature, for: payload, publicKey: publicKey),
              let decoded = try? JSONDecoder().decode(Payload.self, from: Data(payload.utf8)),
              let now = try self.word(word.key), decoded.word == now.signedContent, decoded.certificate == number,
              decoded.expert == row.string("expert"), decoded.qualification == row.string("qualification"), decoded.group == row.string("grp"),
              decoded.date == Date(timeIntervalSince1970: row.double("signed")).formatted(.iso8601)
        else { return .changed(number: number) }
        return .valid(number: number, expert: decoded.expert, qualification: decoded.qualification, at: Date(timeIntervalSince1970: row.double("at")))
    }

    /// How many of a certificate's words still match what was signed.
    public func stillValid(_ certificate: Certificate) throws -> Int {
        try own(where: "id IN (SELECT word_id FROM approval WHERE certificate_id = ?)", [certificate.id]).filter {
            if case .valid(let number, _, _, _) = try check($0) { number == certificate.number } else { false }
        }.count
    }
}
