import Foundation

/// Every label in the app is shown in Tamil first, with English below.
public struct Bilingual: Hashable, Sendable {
    public let tamil: String, english: String
    public init(_ tamil: String, _ english: String) { self.tamil = tamil; self.english = english }
}

public enum WordKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case verb, name, place, animal, plant, person, thing, term, other
    public var id: String { rawValue }
    public var title: Bilingual {
        switch self {
        case .verb: Bilingual("வினை", "Verb")
        case .name: Bilingual("பெயர்", "Name")
        case .place: Bilingual("இடம்", "Place")
        case .animal: Bilingual("விலங்கு", "Animal")
        case .plant: Bilingual("தாவரம்", "Plant")
        case .person: Bilingual("மனிதர்", "Person")
        case .thing: Bilingual("பொருள்", "Thing")
        case .term: Bilingual("கலைச்சொல்", "Technical term")
        case .other: Bilingual("மற்றவை", "Other")
        }
    }
}

public enum Gender: String, CaseIterable, Codable, Sendable, Identifiable {
    case none = "", male, female, both
    public var id: String { rawValue }
    public var title: Bilingual {
        switch self {
        case .none: Bilingual("குறிப்பிடவில்லை", "Not marked")
        case .male: Bilingual("ஆண்பால்", "Male")
        case .female: Bilingual("பெண்பால்", "Female")
        case .both: Bilingual("இருபாலும்", "Male or female")
        }
    }
}

public enum WordStatus: String, CaseIterable, Codable, Sendable {
    case unreviewed, waiting, sentBack, rejected, approved, assigned, certified
    public var title: Bilingual {
        switch self {
        case .unreviewed: Bilingual("சரிபார்க்கப்படவில்லை", "Not reviewed yet")
        case .waiting: Bilingual("ஆசிரியருக்குக் காத்திருக்கிறது", "Waiting for an author")
        case .sentBack: Bilingual("திருப்பி அனுப்பப்பட்டது", "Sent back")
        case .rejected: Bilingual("நிராகரிக்கப்பட்டது", "Rejected")
        case .approved: Bilingual("ஆசிரியர் ஒப்புதல்", "Author approved")
        case .assigned: Bilingual("வல்லுநருக்குக் காத்திருக்கிறது", "Waiting for an expert")
        case .certified: Bilingual("வல்லுநர் சான்று", "Expert reviewed")
        }
    }
}

public enum ExpertGroup: String, CaseIterable, Codable, Sendable, Identifiable {
    case engineering, medicine, science
    public var id: String { rawValue }
    public var title: Bilingual {
        switch self {
        case .engineering: Bilingual("பொறியியல்", "Engineering")
        case .medicine: Bilingual("மருத்துவம்", "Medicine")
        case .science: Bilingual("அறிவியல்", "Science")
        }
    }
}

public enum Role: String, CaseIterable, Codable, Sendable, Identifiable {
    case contributor, author, expert
    public var id: String { rawValue }
    public var title: Bilingual {
        switch self {
        case .contributor: Bilingual("பங்களிப்பாளர்", "Contributor")
        case .author: Bilingual("ஆசிரியர்", "Author")
        case .expert: Bilingual("வல்லுநர்", "Expert")
        }
    }
}

public enum Tense: String, CaseIterable, Codable, Sendable, Identifiable {
    case past, present, future
    public var id: String { rawValue }
    public var title: Bilingual {
        switch self {
        case .past: Bilingual("இறந்த காலம்", "Past")
        case .present: Bilingual("நிகழ்காலம்", "Present")
        case .future: Bilingual("எதிர்காலம்", "Future")
        }
    }
}

/// Who a verb form talks about. The raw value matches the codes in the word database.
public enum Person: String, CaseIterable, Codable, Sendable, Identifiable {
    case he = "3sm", she = "3sf", respectful = "3sh", it = "3sn", they = "3pe", theyThings = "3pn"
    case i = "1s", we = "1p", you = "2s", youAll = "2p"
    public var id: String { rawValue }
    public var title: Bilingual {
        switch self {
        case .he: Bilingual("அவன்", "He")
        case .she: Bilingual("அவள்", "She")
        case .respectful: Bilingual("அவர்", "He or she (respectful)")
        case .it: Bilingual("அது", "It (animal or thing)")
        case .they: Bilingual("அவர்கள்", "They (people)")
        case .theyThings: Bilingual("அவை", "They (animals or things)")
        case .i: Bilingual("நான்", "I")
        case .we: Bilingual("நாங்கள்", "We")
        case .you: Bilingual("நீ", "You")
        case .youAll: Bilingual("நீங்கள்", "You (respectful or many)")
        }
    }
}

public struct VerbForm: Hashable, Sendable {
    public let tense: Tense, person: Person, text: String
}

public struct WordLabel: Hashable, Sendable, Identifiable {
    public let type: String, value: String
    public init(type: String, value: String) { self.type = type; self.value = value }
    public var id: String { type + ":" + value }
}

public struct Subject: Hashable, Sendable, Identifiable {
    public let key: String, title: Bilingual, group: String, count: Int
    public var id: String { key }
}

public struct Word: Identifiable, Hashable, Sendable {
    /// Stable across database rebuilds: the dictionary's own id, or "u12" for a word added here.
    public var key = ""
    /// Set once the word has a working copy in your own database.
    public var userID: Int64?
    public var baseUID: String?
    public var kind: WordKind = .other
    public var tamil = "", also = "", english = "", explanation = "", roman = "", pos = ""
    public var meanings: [String] = []
    public var gender: Gender = .none
    public var subjects: [String] = []
    public var scientific = ""
    public var labels: [WordLabel] = []
    public var country = "", region = "", locality = "", religion = "", community = "", note = ""
    public var standardKey = "", standardTamil = ""
    public var insulting = false, showInsulting = false
    public var picture = "", source = "you", page = ""
    public var status: WordStatus = .waiting
    public var group: ExpertGroup?
    public var addedBy = ""
    /// The verb form that a search matched, such as வந்தான் for வா.
    public var matched: VerbForm?

    public init() {}
    public var id: String { key }
    public var isYours: Bool { baseUID == nil }
    /// All Tamil equivalents, main one first.
    public var allTamil: [String] { [tamil] + also.components(separatedBy: "; ").filter { !$0.isEmpty } }
}

public struct Profile: Identifiable, Hashable, Sendable {
    public var id: Int64, name: String, role: Role, group: ExpertGroup?, qualification: String
    public var hasPIN: Bool, publicKey: Data?, signature: Data?
}

public struct ReviewNote: Identifiable, Hashable, Sendable {
    public let id: Int64, who: String, action: String, note: String, at: Date
}

public struct Certificate: Identifiable, Hashable, Sendable {
    public let id: Int64, number: String, expert: String, qualification: String, group: ExpertGroup
    public let at: Date, words: Int, code: String, file: URL
}

public enum MediaType: String, CaseIterable, Codable, Sendable { case picture, audio, video }

public struct MediaItem: Identifiable, Hashable, Sendable {
    public let id: Int64, type: MediaType, file: URL, credit: String, addedBy: String
}

public struct PictureCredit: Hashable, Sendable {
    public let file: String, artist: String, licence: String, licenceURL: String, width: Int
    public var page: URL? { Commons.page(for: file) }
}

public struct Recording: Identifiable, Hashable, Sendable {
    public let file: String, speaker: String, licence: String, licenceURL: String
    public var id: String { file }
}

public struct GenderPair: Hashable, Sendable {
    public let kind: WordKind, english: String, common: String, male: String, maleEnglish: String, female: String, femaleEnglish: String
}

public enum AppError: LocalizedError, Equatable {
    case notAllowed(String), wrongPIN, missing(String), problem(String)
    public var errorDescription: String? {
        switch self {
        case .notAllowed(let why): why
        case .wrongPIN: "PIN தவறு. That PIN is not right."
        case .missing(let what): what
        case .problem(let what): what
        }
    }
}
