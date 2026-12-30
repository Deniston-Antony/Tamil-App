import AppKit
import AVFoundation
import CryptoKit
import Foundation
import PDFKit
import Testing
@testable import TamilCore

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// The real word database. Uses the one build.sh made, or builds it from Data/ (about ten seconds).
let dictionary: URL = {
    if let path = ProcessInfo.processInfo.environment["TAMIL_DICTIONARY"] { return URL(filePath: path) }
    let built = root.appending(path: "build/dictionary.sqlite")
    if FileManager.default.fileExists(atPath: built.path) { return built }
    try? FileManager.default.createDirectory(at: root.appending(path: "build"), withIntermediateDirectories: true)
    let p = Process()
    p.executableURL = URL(filePath: "/usr/bin/python3")
    p.arguments = [root.appending(path: "Tools/build_database.py").path, root.appending(path: "Data").path, built.path]
    try? p.run(); p.waitUntilExit()
    return built
}()

func newLibrary() throws -> Library {
    try Library(dictionary: dictionary, folder: FileManager.default.temporaryDirectory.appending(path: "TamilAppTests/\(UUID().uuidString)"))
}

func message(_ work: () throws -> Void) -> String {
    do { try work(); return "" } catch { return error.localizedDescription }
}

@Suite struct TextTests {
    @Test func invisibleCharactersAreRemoved() {
        #expect(TamilText.clean("கல்\u{200C}வி") == "கல்வி")
        #expect(TamilText.tidy("  அவன் \n வந்தான் ") == "அவன் வந்தான்")
        #expect(TamilText.clean("கொ") == TamilText.clean("ெகா") || TamilText.clean("க\u{0BC6}\u{0BBE}") == "கொ")
    }
    @Test func wordsKeepTheirVowelSigns() {
        #expect(TamilText.words(in: "யானை, காட்டில்!") == ["யானை", "காட்டில்"])
        #expect(TamilText.isSingleWord("வடிகுழாய்") && !TamilText.isSingleWord("இரத்த அழுத்தம்"))
        #expect(Direction.suited(to: "வா") == .toEnglish && Direction.suited(to: "come") == .toTamil && Direction.suited(to: "12") == nil)
    }
    @Test func printedLinesAreJoinedIntoSentences() {
        #expect(TamilText.joinLines("The pump must be switched off\nbefore anyone opens the cover.\nCall for help.") == "The pump must be switched off before anyone opens the cover.\nCall for help.")
        #expect(TamilText.joinLines("WARNING\nHigh voltage inside this cabinet") == "WARNING\nHigh voltage inside this cabinet")
        #expect(TamilText.joinLines("same words here\nsame words here\nend") == "same words here same words here end")
        #expect(TamilText.joinLines("One.\n\n\n\nTwo.") == "One.\n\nTwo." && TamilText.joinLines("  \n ") == "")
    }
}

@Suite struct SearchTests {
    let library: Library
    init() throws { library = try newLibrary() }
    func first(_ text: String, _ change: (inout WordFilter) -> Void = { _ in }) throws -> [Word] {
        var f = WordFilter(text: text); change(&f)
        return try library.search(f).words
    }

    @Test func findsWordsByTamilEnglishAndSound() throws {
        #expect(try first("யானை").first?.english.contains("elephant") == true)
        #expect(try first("elephant").prefix(3).contains { $0.tamil == "யானை" })
        #expect(try first("yāṉai").contains { $0.tamil == "யானை" })
        #expect(try first("yanai").contains { $0.tamil == "யானை" })
        #expect(try first("!!").isEmpty)
        #expect(try first("\" OR 1=1 --").count < 200)
    }
    @Test(arguments: [("elephant", "யானை"), ("dog", "நாய்"), ("house", "வீடு"), ("sun", "சூரியன் கதிரவன்"), ("tree", "மரம்"), ("mother", "அம்மா தாய்"), ("come", "வா"),
                      ("doctor", "மருத்துவர்"), ("engineer", "பொறியாளர்"), ("heart", "இதயம்"), ("bridge", "பாலம்"), ("water", "நீர் தண்ணீர்"), ("flower", "பூ மலர்")])
    func everydayWordsComeBeforePoeticOnes(english: String, everyday: String) throws {
        let top = try #require(try first(english).first)
        #expect(everyday.split(separator: " ").map(String.init).contains(top.tamil), "found \(top.tamil)")
    }
    @Test func keysOfAMeaning() {
        #expect(TamilText.keys("to come, arrive (somewhere)") == ["come", "arrive"] && TamilText.keys("elephant (Elephas maximus)") == ["elephant"])
    }
    @Test func verbFormsLeadToTheirVerb() throws {
        let w = try #require(try first("வந்தான்").first)
        #expect(w.tamil == "வா" && w.matched?.tense == .past && w.matched?.person == .he)
    }
    @Test func verbTableHasThreeTensesForHeAndShe() throws {
        let come = try #require(try first("வா") { $0.kinds = [.verb] }.first { $0.tamil == "வா" })
        let forms = try library.forms(of: come)
        func f(_ t: Tense, _ p: Person) -> String? { forms.first { $0.tense == t && $0.person == p }?.text }
        #expect(f(.past, .he) == "வந்தான்" && f(.past, .she) == "வந்தாள்")
        #expect(f(.present, .he)?.hasPrefix("வருகி") == true && f(.future, .she) == "வருவாள்")
        #expect(try library.forms(of: [come], person: .she)[come.key]?[.past] == "வந்தாள்")
    }
    @Test func filtersOnlyReturnWhatWasAsked() throws {
        let engineering = Set(library.subjects.filter { $0.group == "engineering" }.map(\.key))
        let found = try first("bearing") { $0.group = "engineering" }
        #expect(!found.isEmpty && found.allSatisfy { !engineering.isDisjoint(with: $0.subjects) })
        #expect(try first("catheter") { $0.group = "medicine" }.allSatisfy { !$0.subjects.isEmpty })
        #expect(try first("") { $0.kinds = [.person]; $0.gender = .female }.allSatisfy { $0.kind == .person && ($0.gender == .female || $0.gender == .both) })
        #expect(try first("") { $0.kinds = [.place] }.count > 100)
        #expect(try library.search(WordFilter(text: "", group: "engineering")).total > 60_000)
        #expect(try library.search(WordFilter(text: "", group: "medicine")).total > 40_000)
    }
    @Test func maleAndFemaleWordsArePaired() throws {
        #expect(try library.pair(for: "மாணவன்")?.female == "மாணவி")
        #expect(try library.pair(for: "மாணவி")?.male == "மாணவன்")
        #expect(try library.pairs().filter { $0.kind == .animal }.count >= 15)
    }
    @Test(arguments: [("யானை", WordKind.animal), ("மாமரம்", .plant), ("மருத்துவர்", .person), ("மதுரை", .place), ("கப்பல்", .thing), ("வா", .verb), ("கவலை", .other)])
    func wordsAreInTheRightList(tamil: String, kind: WordKind) throws {
        #expect(try first(tamil).first { $0.tamil == tamil && $0.source == "enwiktionary" }?.kind == kind)
    }
    @Test func moreWordsCanBeShown() throws {
        let f = WordFilter(kinds: [.name]), few = try library.search(f, limit: 50), all = try library.search(f, limit: 5000)
        #expect(few.words.count == 50 && all.words.count == all.total && few.total == all.total)
        #expect(Array(all.words.prefix(50)) == few.words && Set(all.words.map(\.key)).count == all.total)
    }
    @Test func listsLeaveOutIntimateLaterMeanings() throws {
        let bell = try #require(try newLibrary().search(WordFilter(text: "மணி", kinds: [.thing])).words.first { $0.tamil == "மணி" })
        #expect(bell.english.hasPrefix("bell") && !bell.english.contains("penis") && bell.meanings.contains("penis"))
    }
    @Test func theEverydayMeaningComesFirst() throws {
        let l = try newLibrary()
        for (word, meaning) in [("பாலம்", "bridge"), ("அப்பா", "father"), ("பாடல்", "song"), ("நதி", "river")] {
            #expect(try l.search(WordFilter(text: word)).words.first?.english.hasPrefix(meaning) == true, "\(word)")
        }
    }
    @Test func scientificNamesBelongToTheWord() throws {
        let l = try newLibrary()
        #expect(try l.search(WordFilter(text: "கிளி", kinds: [.animal])).words.first?.scientific == "Psittacula krameri")
        #expect(try l.search(WordFilter(text: "எஸ்தர்", kinds: [.name])).words.first?.scientific == "")
        #expect(try l.search(WordFilter(text: "தக்காளி", kinds: [.plant])).words.first?.scientific == "Solanum lycopersicum")
        #expect(try l.search(WordFilter(text: "நாற்காலி", kinds: [.thing])).words.first?.picture.isEmpty == false)
    }
    @Test(.timeLimit(.minutes(1))) func aWholePageInTheSearchBoxIsNoProblem() throws {
        let start = Date.now
        _ = try library.search(WordFilter(text: String(repeating: "a ", count: 3000)))
        #expect(Date.now.timeIntervalSince(start) < 10)
    }
    @Test func insultingWordsAreHiddenButCounted() throws {
        let row = try #require(try library.db.rows("SELECT tamil FROM base.entry WHERE insulting = 1 LIMIT 1").first)
        let result = try library.search(WordFilter(text: row.string("tamil")))
        #expect(result.hidden > 0 && result.words.allSatisfy { !$0.insulting })
    }
    @Test func everySourceIsCredited() throws {
        let credits = try String(contentsOf: root.appending(path: "CREDITS.md"), encoding: .utf8)
        for source in Source.all where !source.home.isEmpty { #expect(credits.contains(source.home), "\(source.name) is missing from CREDITS.md") }
        let used = try library.db.rows("SELECT DISTINCT source FROM base.entry").map { $0.string("source") }
        #expect(used.allSatisfy { key in Source.words.contains { $0.key == key } })
    }
    @Test func technicalTermsAreFoundInText() throws {
        let found = try library.terms(in: "The patient has high blood pressure, and the catheters were changed. Check the ball bearing.").map(\.text)
        #expect(found.contains("high blood pressure") || found.contains("blood pressure"))
        #expect(found.contains("catheters") && found.contains("ball bearing"))
        #expect(!found.contains("the") && !found.contains("bearing"))
        #expect(try library.lookUp("catheter").contains { $0.subjects.contains("medicine") })
        #expect(try library.lookUp("the quick brown fox").isEmpty)
    }
}

@Suite struct ReviewTests {
    let library: Library, contributor: Profile, author: Profile, engineer: Profile, doctor: Profile
    init() throws {
        library = try newLibrary()
        contributor = try library.addProfile(name: "Meena", role: .contributor)
        author = try library.addProfile(name: "Kannan", role: .author)
        engineer = try library.addProfile(name: "Priya", role: .expert, group: .engineering, qualification: "B.E. Mechanical", pin: "246810")
        doctor = try library.addProfile(name: "Arun", role: .expert, group: .medicine, qualification: "M.B.B.S.", pin: "135790")
    }
    func sample(_ tamil: String = "சோதனைச்சொல்", _ english: String = "test word") -> Word {
        var w = Word(); w.tamil = tamil; w.english = english; w.kind = .thing
        w.region = "Kongu"; w.locality = "Erode"; w.religion = "Hindu"; w.community = "Weavers"
        return w
    }

    @Test func addingAWord() throws {
        #expect(message { try library.add(sample("test"), by: contributor) }.contains("Tamil letters"))
        #expect(message { try library.add(sample("சொல்", ""), by: contributor) }.contains("meaning"))
        let w = try library.add(sample(), by: contributor)
        #expect(w.status == .waiting && w.region == "Kongu" && w.locality == "Erode" && w.religion == "Hindu" && w.community == "Weavers" && w.addedBy == "Meena")
        #expect(try library.search(WordFilter(text: "சோதனை")).words.contains { $0.key == w.key })
        #expect(try library.search(WordFilter(text: "test wo")).words.contains { $0.key == w.key })
        for label in [WordLabel(type: "region", value: "Kongu"), WordLabel(type: "religion", value: "Hindu"), WordLabel(type: "community", value: "Weavers")] {
            var f = WordFilter(); f.label = label
            #expect(try library.search(f).words.contains { $0.key == w.key })
        }
        #expect(try library.labels("community").contains("Weavers"))
        #expect(try library.authorQueue().map(\.key) == [w.key])
    }
    @Test func profilesNeverStoreReligionOrCaste() throws {
        let columns = Set(try library.db.rows("PRAGMA table_info(profile)").map { $0.string("name") })
        #expect(columns.isDisjoint(with: ["religion", "community", "caste", "region"]))
    }
    @Test func onlyAuthorsApprove() throws {
        let w = try library.add(sample(), by: contributor)
        #expect(message { try library.approve(w, by: contributor) }.contains("Only an author"))
        #expect(message { try library.approve(w, by: engineer) }.contains("Only an author"))
        #expect(message { try library.sendBack(w, by: author, note: " ") }.contains("what needs to change"))
        try library.sendBack(w, by: author, note: "Which village?")
        #expect(try library.word(w.key)?.status == .sentBack)
        var fixed = try #require(try library.word(w.key)); fixed.scientific = "Testus wordus"
        #expect(try library.approve(fixed, by: author).status == .approved)
        #expect(try library.notes(for: fixed).map(\.action) == ["corrected and approved", "sent back", "added"])
        let other = try library.add(sample("வேறுசொல்"), by: contributor)
        try library.reject(other, by: author)
        #expect(try library.search(WordFilter(text: "வேறுசொல்")).words.isEmpty)
    }
    @Test func approvingADictionaryWordKeepsOneCopy() throws {
        let before = try library.search(WordFilter(text: "யானை"))
        var w = try #require(before.words.first); w.scientific = "Elephas maximus"
        let approved = try library.approve(w, by: author)
        #expect(approved.key == w.key && approved.status == .approved && approved.scientific == "Elephas maximus")
        let after = try library.search(WordFilter(text: "யானை"))
        #expect(after.total == before.total && after.words.filter { $0.key == w.key }.count == 1)
        #expect(after.words.first?.key == w.key)
        var f = WordFilter(); f.status = .reviewed
        #expect(try library.search(f).words.map(\.key) == [w.key])
    }
    @Test func expertsSeeOnlyTheirOwnGroup() throws {
        let w = try library.add(sample(), by: contributor)
        #expect(message { try library.assign(w, to: .engineering, by: author) }.contains("Approve the word"))
        try library.approve(w, by: author)
        try library.assign(w, to: .engineering, by: author)
        #expect(try library.expertQueue(.engineering).count == 1 && library.expertQueue(.medicine).isEmpty)
        #expect(message { try library.certify([w], by: doctor, pin: "135790") }.contains("not waiting"))
        #expect(message { try library.certify([w], by: author, pin: "") }.contains("expert"))
        #expect(message { try library.certify([w], by: engineer, pin: "0000") }.contains("PIN"))
        #expect(try library.certificates().isEmpty)
        try library.sendBack(w, by: engineer, note: "Add the size")
        #expect(try library.word(w.key)?.status == .sentBack)
    }
    @Test func expertsNeedAPinAndQualification() {
        #expect(message { try library.addProfile(name: "X", role: .expert, group: .science, qualification: "PhD", pin: "12345") }.contains("PIN"))
        #expect(message { try library.addProfile(name: "X", role: .expert, group: .science, pin: "123456") }.contains("qualification"))
        #expect(message { try library.addProfile(name: " ", role: .author) }.contains("name"))
    }
    @Test func certificatesAreSignedAndTamperingIsNoticed() throws {
        let one = try library.assign(library.approve(library.add(sample("தாங்கி உருளை", "roller bearing"), by: contributor), by: author), to: .engineering, by: author)
        let two = try library.assign(library.approve(library.add(sample("சுழலி", "turbine"), by: contributor), by: author), to: .engineering, by: author)
        let c = try library.certify([one, two], by: engineer, pin: "246810", at: Date(timeIntervalSince1970: 1_785_000_000))
        #expect(c.number == "TA-2026-0001" && c.words == 2)
        #expect(try library.word(one.key)?.status == .certified)
        guard case .valid(let number, let expert, _, _) = try library.check(one) else { Issue.record("signature should be valid"); return }
        #expect(number == c.number && expert == "Priya")
        #expect(try library.stillValid(c) == 2)

        let pdf = try #require(PDFDocument(url: c.file)), text = pdf.string ?? ""
        #expect(text.contains("NOT AN OFFICIAL CERTIFICATION") && text.contains("TA-2026-0001") && text.contains("B.E. Mechanical") && text.contains("roller bearing") && text.contains(c.code))

        // An author's later edit cancels the approval and returns the word to the experts.
        var edited = try #require(try library.word(one.key)); edited.english = "ball bearing"
        #expect(try library.approve(edited, by: author).status == .assigned)
        #expect(try library.check(edited) == .changed(number: c.number))
        // A change made behind the app's back is noticed too.
        try library.db.rows("UPDATE word SET english = 'pump' WHERE id = ?", [two.userID])
        #expect(try library.check(two) == .changed(number: c.number))
        #expect(try library.stillValid(c) == 0)
        // Signing again gives a new certificate.
        #expect(try library.certify([edited], by: engineer, pin: "246810", at: Date(timeIntervalSince1970: 1_785_000_000)).number == "TA-2026-0002")
        guard case .valid = try library.check(edited) else { Issue.record("new signature should be valid"); return }
        try library.removeProfile(engineer)
        #expect(try library.certificates().count == 2 && !library.profiles().contains { $0.id == engineer.id })
        #expect(message { try library.certify([two], by: engineer, pin: "246810") } != "")
    }
    @Test func longCertificatesSayNotOfficialOnEveryPage() throws {
        let words = (1...70).map { i in sample("சொல் \(i)", "word number \(i) with a longer English meaning to fill the line") }
        let c = Certificate(id: 1, number: "TA-2026-0009", expert: "Priya", qualification: "B.E.", group: .engineering, at: .now, words: 70, code: "AAAA", file: URL(filePath: "/tmp/x"))
        let pdf = try #require(PDFDocument(data: try CertificatePDF.data(c, words: words, signature: nil)))
        #expect(pdf.pageCount >= 3)
        for i in 0..<pdf.pageCount { #expect(pdf.page(at: i)?.string?.contains("NOT AN OFFICIAL CERTIFICATION") == true) }
        #expect(pdf.string?.contains("word number 70") == true)
    }
    /// Signs one word and returns it with its certificate.
    func signed() throws -> (word: Word, certificate: Certificate) {
        let w = try library.assign(library.approve(library.add(sample("சுழலி", "turbine"), by: contributor), by: author), to: .engineering, by: author)
        return (w, try library.certify([w], by: engineer, pin: "246810"))
    }
    @Test(arguments: [("turbine", "engineering"), ("catheter", "medicine"), ("heart", nil)]) func theWordPageShowsTheCorrectedMeaning(text: String, group: String?) throws {
        var w = try #require(try library.search(WordFilter(text: text, group: group)).words.first { group != nil || $0.meanings.count > 1 })
        #expect(try library.approve(w, by: author).meanings == w.meanings)  // nothing corrected, nothing changed
        w = try #require(try library.word(w.key)); w.english = "first meaning; second meaning"
        let corrected = try library.approve(w, by: author)
        #expect(corrected.english == "first meaning; second meaning" && corrected.meanings == ["first meaning", "second meaning"])
        #expect(try library.word(w.key)?.meanings == ["first meaning", "second meaning"])
    }
    @Test(arguments: ["meanings = '[\"pump\"]'", "note = 'x'", "picture = 'Pump.jpg'", "standard_tamil = 'பம்பு'", "explanation = 'x'"]) func theSignatureCoversWhatThePageShows(change: String) throws {
        let (w, c) = try signed()
        #expect(try library.stillValid(c) == 1)
        try library.db.exec("UPDATE word SET \(change)")
        #expect(try library.check(w) == .changed(number: c.number) && library.stillValid(c) == 0)
    }
    @Test func falseCertificatesAreNoticed() throws {
        let (w, c) = try signed()
        try library.db.exec("UPDATE certificate SET expert = 'Somebody Else'")
        #expect(try library.stillValid(c) == 0)
        try library.db.exec("UPDATE certificate SET expert = 'Priya'")
        #expect(try library.stillValid(c) == 1)
        // The same words, signed with a key that is not the expert's.
        let row = try #require(try library.db.rows("SELECT payload FROM approval").first), other = Curve25519.Signing.PrivateKey()
        try library.db.rows("UPDATE approval SET signature = ?, public_key = ?", [try other.signature(for: Data(row.string("payload").utf8)), other.publicKey.rawRepresentation])
        #expect(try library.check(w) == .changed(number: c.number))
    }
    @Test func aPinCannotBeWalkedAround() throws {
        #expect(try library.profileToOpen(last: engineer.id)?.id == contributor.id)
        #expect(try library.profileToOpen(last: author.id)?.id == author.id)
        try library.removeProfile(contributor); try library.removeProfile(author)
        #expect(try library.profileToOpen(last: engineer.id) == nil)
        #expect(message { try library.setSignature(Data([1]), for: engineer, pin: "000000") }.contains("PIN"))
        #expect(try library.profiles().first { $0.id == engineer.id }?.signature == nil)
        try library.setSignature(Data([1]), for: engineer, pin: "246810")
        #expect(try library.profiles().first { $0.id == engineer.id }?.signature == Data([1]))
    }
    @Test func pinsFromTheFirstVersionStillWork() throws {
        let salt = Signing.newSalt(), key = try Signing.key(from: "2468", salt: salt, rounds: Signing.oldRounds)
        try library.db.rows("UPDATE profile SET pin_salt = ?, pin_check = ?, sealed_key = ? WHERE id = ?", [salt, Signing.check(key), try Signing.seal(Curve25519.Signing.PrivateKey(), with: key), engineer.id])
        #expect(try library.isRight(pin: "2468", for: engineer) && !library.isRight(pin: "2469", for: engineer))
    }
    @Test func pinIsNotStored() throws {
        #expect(try library.isRight(pin: "246810", for: engineer) && !library.isRight(pin: "246811", for: engineer))
        for row in try library.db.rows("SELECT * FROM profile") { for v in row.columns.values { #expect(v != .text("246810") && v != .blob(Data("246810".utf8))) } }
    }
    @Test func editsSurviveReopening() throws {
        let w = try library.add(sample(), by: contributor)
        #expect(try Library(dictionary: dictionary, folder: library.folder).word(w.key)?.tamil == w.tamil)
    }
}

@Suite struct MediaTests {
    @Test func picturesAreShrunkAndRemovable() async throws {
        let library = try newLibrary(), who = try library.addProfile(name: "Meena", role: .contributor)
        let word = try #require(try library.search(WordFilter(text: "யானை")).words.first)
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 1500, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let file = library.folder.appending(path: "big.png"), note = library.folder.appending(path: "note.txt")
        try #require(rep.representation(using: .png, properties: [:])).write(to: file); try Data("x".utf8).write(to: note)
        let item = try await library.addMedia(file, to: word, credit: "My photo", by: who)
        #expect(item.type == .picture && NSImageRep(contentsOf: item.file)?.pixelsWide == 1600)
        #expect(try library.media(for: word).map(\.credit) == ["My photo"])
        await #expect(throws: AppError.self) { try await library.addMedia(note, to: word, by: who) }
        try library.removeMedia(item)
        #expect(try library.media(for: word).isEmpty && !FileManager.default.fileExists(atPath: item.file.path))
    }
    @Test func soundsAndShortVideosAreKept() async throws {
        let library = try newLibrary(), who = try library.addProfile(name: "Meena", role: .contributor)
        let word = try #require(try library.search(WordFilter(text: "யானை")).words.first)
        let tone = library.folder.appending(path: "tone.wav")
        try Self.writeTone(to: tone)
        let short = library.folder.appending(path: "short.mov"), long = library.folder.appending(path: "long.mov")
        try await Self.writeVideo(to: short, seconds: 2); try await Self.writeVideo(to: long, seconds: 62)
        #expect(try await library.addMedia(tone, to: word, by: who).type == .audio)
        let video = try await library.addMedia(short, to: word, by: who)
        #expect(video.type == .video && video.file.pathExtension == "mp4" && FileManager.default.fileExists(atPath: video.file.path))
        let before = try await Self.place(short), after = try await Self.place(video.file)
        #expect(before != nil && after == nil)  // where it was taken is left out
        await #expect(throws: AppError.self) { try await library.addMedia(long, to: word, by: who) }
        #expect(try library.media(for: word).map(\.type) == [.audio, .video])
    }
    static func writeTone(to url: URL) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1)), buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 11_025))
        buffer.frameLength = 11_025
        for i in 0..<11_025 { buffer.floatChannelData![0][i] = sin(Float(i) * 0.125) * 0.2 }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }
    static func place(_ url: URL) async throws -> String? {
        for item in try await AVURLAsset(url: url).load(.metadata) { if let s = try await item.load(.stringValue), s.contains("+09.9252") { return s } }
        return nil
    }
    static func writeVideo(to url: URL, seconds: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let place = AVMutableMetadataItem()
        place.identifier = .quickTimeMetadataLocationISO6709; place.dataType = kCMMetadataBaseDataType_UTF8 as String; place.value = "+09.9252+078.1198/" as NSString
        writer.metadata = [place]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        var frame: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &frame)
        for second in 0..<seconds {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            frames.append(try #require(frame), withPresentationTime: CMTime(value: CMTimeValue(second), timescale: 1))
        }
        input.markAsFinished(); writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds), timescale: 1))
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }
    @Test func picturesDroppedOnTheTextBoxAreFound() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "TamilAppTests/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let picture = folder.appending(path: "a b.png"); try Data("x".utf8).write(to: picture)
        #expect(Pictures.dropped("", picture.path)?.path == picture.path && Pictures.dropped("Hello ", "Hello " + picture.path)?.path == picture.path)
        #expect(Pictures.dropped("", picture.absoluteString)?.path == picture.path)
        #expect(Pictures.dropped("", folder.appending(path: "missing.png").path) == nil && Pictures.dropped("", "and/or.png") == nil && Pictures.dropped("a", "ab") == nil)
    }
    @Test func commonsAddresses() {
        #expect(Commons.address(for: "Example.jpg")?.absoluteString == "https://upload.wikimedia.org/wikipedia/commons/a/a9/Example.jpg")
        #expect(Commons.address(for: "Example.jpg", width: 4000, size: .small)?.absoluteString == "https://upload.wikimedia.org/wikipedia/commons/thumb/a/a9/Example.jpg/500px-Example.jpg")
        #expect(Commons.address(for: "Example.jpg", width: 300, size: .small)?.absoluteString.contains("thumb") == false)
        #expect(Commons.page(for: "a b (c)?.jpg")?.absoluteString == "https://commons.wikimedia.org/wiki/File:A_b_(c)%3F.jpg")
    }
    @Test func speciesReplies() throws {
        let good = Data(#"{"usageKey":5219461,"scientificName":"Elephas maximus Linnaeus, 1758","rank":"SPECIES","status":"ACCEPTED","confidence":99,"matchType":"EXACT","kingdom":"Animalia","family":"Elephantidae"}"#.utf8)
        let s = try #require(try SpeciesName.decode(good))
        #expect(s.exact && s.kingdom == "Animalia" && s.page?.absoluteString.hasSuffix("5219461") == true)
        #expect(try SpeciesName.decode(Data(#"{"confidence":100,"matchType":"NONE"}"#.utf8)) == nil)
    }
}

let translator = Translator(folder: .applicationSupportDirectory.appending(path: "Tamil App/Translator"), script: root.appending(path: "Tools/helper.py"))

/// Uses the real translator, so it runs only where setup.sh has installed it.
/// Answers in place of Wikimedia: first "wait a second", then the file.
final class BusyServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var refusals = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let busy = Self.refusals > 0
        if busy { Self.refusals -= 1 }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: busy ? 429 : 200, httpVersion: nil, headerFields: busy ? ["Retry-After": "1"] : [:])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("picture".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite struct PictureLineTests {
    @Test func waitsWhenWikimediaAsks() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "TamilAppTests/\(UUID().uuidString)"), settings = URLSessionConfiguration.ephemeral
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        settings.protocolClasses = [BusyServer.self]
        BusyServer.refusals = 1
        let url = try #require(Commons.address(for: "Example.jpg", width: 4000, size: .small)), started = ContinuousClock.now
        #expect(Commons.local(url, in: folder) == nil)
        let file = try await Commons.fetch(url, into: folder, using: URLSession(configuration: settings))
        #expect(try Data(contentsOf: file) == Data("picture".utf8))
        #expect(ContinuousClock.now - started >= .seconds(1) && BusyServer.refusals == 0)
        #expect(Commons.local(url, in: folder) == file)
    }

    @Test func openWordGoesFirst() async throws {
        actor Order { var names: [String] = []; func add(_ n: String) { names.append(n) } }
        let line = PictureLine(), order = Order()
        try await line.enter(first: false); try await line.enter(first: false)  // both places are taken
        func ask(_ name: String, first: Bool) async throws -> Task<Void, Error> {
            let t = Task { try await line.enter(first: first); await order.add(name); await line.leave() }
            try await Task.sleep(for: .milliseconds(60))
            return t
        }
        let list = try await ask("list", first: false), gone = try await ask("scrolled away", first: false), open = try await ask("open", first: true)
        gone.cancel()
        await #expect(throws: CancellationError.self) { try await gone.value }
        #expect(await order.names.isEmpty)
        await line.leave()
        try await open.value; try await list.value
        #expect(await order.names == ["open", "list"])
    }
}

@Suite(.enabled(if: translator.isInstalled), .serialized) struct TranslatorTests {
    @Test func translatesBothWays() async throws {
        let tamil = try await translator.translate("The water pump is working.", .toTamil)
        #expect(TamilText.hasTamil(tamil) && !TamilText.hasLatin(tamil))
        let english = try await translator.translate("அவருக்கு 250 மி.கி. பாராசிட்டமால் கொடுக்கப்பட்டது.", .toEnglish)
        #expect(english.contains("250 mg") && english.lowercased().contains("paracetamol"))
        // Several requests at once each get their own answer.
        async let one = translator.translate("The dog is sleeping.", .toTamil), two = translator.translate("அவள் பாடுகிறாள்.", .toEnglish)
        let both = try await (one, two)
        #expect(both.0.contains("நாய்") && both.1.lowercased().contains("sing"))
    }
    @Test func readsPictures() async throws {
        let tamil = try Self.picture(of: "இது ஒரு பெரிய பாலம்."), tilted = try Self.picture(of: "இது ஒரு பெரிய பாலம்.", tilt: 6), english = try Self.picture(of: "The bridge is closed today.")
        #expect(try await translator.readTamil(tamil).contains("பெரிய பாலம்"))
        #expect(try await translator.readTamil(tilted).contains("பெரிய பாலம்"))
        #expect(try await ImageText.english(in: english).contains("bridge is closed"))
        await #expect(throws: AppError.self) { try await translator.readTamil(URL(filePath: "/missing.png")) }
    }
    @Test func stopsAndStartsAgain() async throws {
        _ = try await translator.translate("Hello.", .toTamil)
        #expect(await translator.isRunning)
        await translator.stop()
        #expect(await !translator.isRunning)
        #expect(try await !translator.translate("Hello.", .toTamil).isEmpty)
        await translator.stop()
    }
    static func picture(of text: String, tilt: CGFloat = 0) throws -> URL {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1400, pixelsHigh: 260, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 1400, height: 260).fill()
        NSGraphicsContext.current?.cgContext.rotate(by: tilt * .pi / 180)
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 64), .foregroundColor: NSColor.black]).draw(at: NSPoint(x: 50, y: 90))
        let url = FileManager.default.temporaryDirectory.appending(path: "TamilAppTests-\(UUID().uuidString).png")
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }
}
