import SwiftUI
import TamilCore

enum Page: String, CaseIterable, Identifiable, Hashable {
    case lookUp, verbs, names, places, animals, plants, people, things, pictures
    case engineering, medicine, science, otherSubjects
    case translate, add, author, expert, certificates, profiles, credits
    var id: String { rawValue }

    var title: Bilingual {
        switch self {
        case .lookUp: Bilingual("சொல் தேடு", "Look up a word")
        case .verbs: Bilingual("வினைகளும் காலங்களும்", "Verbs and tenses")
        case .names: Bilingual("பெயர்கள்", "Names")
        case .places: Bilingual("இடங்கள்", "Places")
        case .animals: Bilingual("விலங்குகள்", "Animals")
        case .plants: Bilingual("தாவரங்கள்", "Plants")
        case .people: Bilingual("மனிதர்கள்", "People")
        case .things: Bilingual("பொருள்கள்", "Things")
        case .pictures: Bilingual("படங்கள்", "Pictures")
        case .engineering: Bilingual("பொறியியல்", "Engineering")
        case .medicine: Bilingual("மருத்துவம்", "Medicine")
        case .science: Bilingual("அறிவியல்", "Science")
        case .otherSubjects: Bilingual("பிற துறைகள்", "Other subjects")
        case .translate: Bilingual("மொழிபெயர்ப்பு", "Translate")
        case .add: Bilingual("சொல் சேர்", "Add a word")
        case .author: Bilingual("ஆசிரியர் ஆய்வு", "Author review")
        case .expert: Bilingual("வல்லுநர் ஆய்வு", "Expert review")
        case .certificates: Bilingual("சான்றுகள்", "Certificates")
        case .profiles: Bilingual("பயனர்கள்", "Profiles")
        case .credits: Bilingual("நன்றியும் அறிவிப்பும்", "Credits and notices")
        }
    }

    var icon: String {
        switch self {
        case .lookUp: "magnifyingglass"
        case .verbs: "figure.walk"
        case .names: "person.text.rectangle"
        case .places: "mappin.and.ellipse"
        case .animals: "pawprint"
        case .plants: "leaf"
        case .people: "person.2"
        case .things: "shippingbox"
        case .pictures: "photo.on.rectangle"
        case .engineering: "gearshape.2"
        case .medicine: "cross.case"
        case .science: "atom"
        case .otherSubjects: "books.vertical"
        case .translate: "character.bubble"
        case .add: "plus.circle"
        case .author: "pencil.and.list.clipboard"
        case .expert: "checkmark.seal"
        case .certificates: "doc.richtext"
        case .profiles: "person.crop.circle"
        case .credits: "info.circle"
        }
    }

    /// The filter a word page starts with. Nil for pages that are not word lists.
    var filter: WordFilter? {
        switch self {
        case .lookUp: WordFilter()
        case .names: WordFilter(kinds: [.name])
        case .places: WordFilter(kinds: [.place])
        case .animals: WordFilter(kinds: [.animal])
        case .plants: WordFilter(kinds: [.plant])
        case .people: WordFilter(kinds: [.person])
        case .things: WordFilter(kinds: [.thing])
        case .engineering: WordFilter(group: "engineering")
        case .medicine: WordFilter(group: "medicine")
        case .science: WordFilter(group: "science")
        case .otherSubjects: WordFilter(group: "other")
        default: nil
        }
    }

    static let sections: [(Bilingual, [Page])] = [
        (Bilingual("சொற்கள்", "Words"), [.lookUp, .verbs, .names, .places, .animals, .plants, .people, .things, .pictures]),
        (Bilingual("துறைகள்", "Subjects"), [.engineering, .medicine, .science, .otherSubjects]),
        (Bilingual("கருவிகள்", "Tools"), [.translate, .add]),
        (Bilingual("சரிபார்ப்பு", "Review"), [.author, .expert, .certificates]),
        (Bilingual("பற்றி", "About"), [.profiles, .credits]),
    ]
}

@MainActor
final class AppModel: ObservableObject {
    let library: Library
    let translator: Translator
    @Published var page: Page? = .lookUp
    @Published var profile: Profile?
    @Published private(set) var profiles: [Profile] = []
    @Published var problem: String?
    /// Goes up when words change, so that open lists load again.
    @Published private(set) var version = 0
    /// Each page keeps its own search and selection while the app is open.
    @Published var filters: [Page: WordFilter] = [:]
    @Published var selection: [Page: String] = [:]

    static var folder: URL { URL.applicationSupportDirectory.appending(path: "Tamil App") }

    init(dictionary: URL, folder: URL, helper: URL) throws {
        library = try Library(dictionary: dictionary, folder: folder)
        translator = Translator(folder: AppModel.folder.appending(path: "Translator"), script: helper)
        profiles = try library.profiles()
        let last = library.setting("profile").flatMap(Int64.init)
        profile = profiles.first { $0.id == last } ?? profiles.first
    }

    func use(_ profile: Profile?) {
        self.profile = profile
        library.set("profile", profile.map { String($0.id) } ?? "")
    }

    func reloadProfiles(select: Profile? = nil) {
        profiles = (try? library.profiles()) ?? []
        use(select.flatMap { s in profiles.first { $0.id == s.id } } ?? profiles.first { $0.id == profile?.id } ?? profiles.first)
    }

    func changed() { version += 1 }

    /// Runs something that can fail and shows the reason if it does.
    @discardableResult
    func attempt<T>(_ work: () throws -> T) -> T? {
        do { return try work() } catch { problem = error.localizedDescription; return nil }
    }

    @discardableResult
    func attempt<T>(_ work: () async throws -> T) async -> T? {
        do { return try await work() } catch { problem = error.localizedDescription; return nil }
    }

    /// The chosen word of a page. Setting it to the same word again does nothing, so lists do not reload in the middle of a change.
    func choice(on page: Page) -> Binding<String?> {
        Binding { self.selection[page] } set: { if self.selection[page] != $0 { self.selection[page] = $0 } }
    }

    func waiting(on page: Page) -> Int {
        switch page {
        case .author: library.count([.waiting, .sentBack])
        case .expert: library.count([.assigned], group: profile?.role == .expert ? profile?.group : nil)
        default: 0
        }
    }

    /// Opens a word on the look-up page.
    func open(_ word: Word) {
        filters[.lookUp] = WordFilter(text: word.tamil)
        selection[.lookUp] = word.key
        page = .lookUp
    }
}
