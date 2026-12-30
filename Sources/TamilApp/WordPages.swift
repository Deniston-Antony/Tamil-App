import SwiftUI
import TamilCore

struct WordRow: View {
    let word: Word
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(word.tamil).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                Text(word.english.isEmpty ? word.explanation : word.english).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                if let m = word.matched {
                    Text("\(m.text): \(m.tense.title.tamil), \(m.person.title.tamil) · \(m.tense.title.english.lowercased()), \(m.person.title.english.lowercased())")
                        .font(.system(size: 11)).foregroundStyle(Color.peacock)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                if word.status != .unreviewed { Image(systemName: word.status.icon).foregroundStyle(word.status.color).help(word.status.title.line) }
                if !word.picture.isEmpty { Image(systemName: "photo").foregroundStyle(.tertiary).imageScale(.small).accessibilityLabel("Has a picture") }
                if !word.region.isEmpty { Text(word.region).font(.system(size: 10)).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 3)
    }
}

/// Search box, filters, results and the chosen word. Used by every word page.
struct WordListPage: View {
    let page: Page
    @EnvironmentObject private var model: AppModel
    @State private var result = SearchResult()
    @State private var loaded = false
    @State private var limit = 200
    @FocusState private var searching: Bool

    private var filter: Binding<WordFilter> {
        Binding { model.filters[page] ?? page.filter ?? WordFilter() } set: { model.filters[page] = $0 }
    }
    private var selection: Binding<String?> { model.choice(on: page) }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    TwoLines(text: page.title, size: 18)
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("தமிழ் அல்லது English", text: filter.text).textFieldStyle(.plain).font(.system(size: 15)).focused($searching)
                        if !filter.wrappedValue.text.isEmpty {
                            Button { filter.wrappedValue.text = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(.secondary).help("Clear")
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(searching ? Color.peacock : Color(nsColor: .separatorColor)))
                    FilterBar(page: page, filter: filter)
                }
                .padding(12)
                Divider()
                List(selection: selection) {
                    ForEach(result.words) { WordRow(word: $0).tag($0.key) }
                }
                .listStyle(.inset)
                .overlay {
                    if loaded && result.words.isEmpty {
                        Empty(text: page == .lookUp && filter.wrappedValue.text.isEmpty ? Bilingual("தேட ஒரு சொல்லை எழுதுங்கள்", "Type a word to look it up") : Bilingual("எதுவும் கிடைக்கவில்லை", "Nothing found"), icon: "text.magnifyingglass")
                    }
                }
                Divider()
                ListFooter(shown: result.words.count, total: result.total, things: Bilingual("சொற்கள்", "words"),
                           note: result.hidden > 0 ? "  ·  \(result.hidden) insulting hidden" : "", limit: $limit)
            }
            .frame(minWidth: 300, idealWidth: 360, maxWidth: 520, maxHeight: .infinity)

            Group {
                if let key = selection.wrappedValue, let word = try? model.library.word(key) {
                    WordDetail(word: word).id(key)
                } else {
                    Empty(text: Bilingual("ஒரு சொல்லைத் தேர்ந்தெடுங்கள்", "Choose a word to see its details"), icon: page.icon)
                }
            }
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: Reload(filter: filter.wrappedValue, version: model.version, limit: limit)) { await load() }
        .onChange(of: filter.wrappedValue) { limit = 200 }
        .background {
            Button("Search") { searching = true }.keyboardShortcut("f").hidden()
        }
    }

    private struct Reload: Hashable { let filter: WordFilter, version: Int, limit: Int }

    private func load() async {
        try? await Task.sleep(for: .milliseconds(filter.wrappedValue.text.isEmpty ? 0 : 120))  // wait for a pause in typing
        if Task.isCancelled { return }
        let f = filter.wrappedValue, library = model.library, limit = limit
        let found = await Task.detached { Result { try library.search(f, limit: limit) } }.value
        if Task.isCancelled { return }
        if let r = model.attempt({ try found.get() }) { result = r; loaded = true }
        await Task.yield()  // let the list finish before its selection changes
        if !f.text.isEmpty, selection.wrappedValue == nil || !result.words.contains(where: { $0.key == selection.wrappedValue }) { selection.wrappedValue = result.words.first?.key }
    }
}

struct FilterBar: View {
    let page: Page
    @Binding var filter: WordFilter
    @EnvironmentObject private var model: AppModel

    private var subjects: [Subject] { model.library.subjects.filter { $0.group == page.filter?.group && $0.count > 0 } }
    private var showsGender: Bool { [.names, .animals, .people].contains(page) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsGender {
                Picker("பால் · Gender", selection: $filter.gender) {
                    Text("எல்லாம் · All").tag(Gender?.none)
                    Text("ஆண் · Male").tag(Gender?.some(.male))
                    Text("பெண் · Female").tag(Gender?.some(.female))
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            HStack(spacing: 8) {
                if page == .lookUp {
                    Picker("வகை · Kind", selection: Binding { filter.kinds.first } set: { filter.kinds = $0.map { [$0] } ?? [] }) {
                        Text("எல்லா வகையும் · All kinds").tag(WordKind?.none)
                        ForEach(WordKind.allCases) { Text($0.title.line).tag(WordKind?.some($0)) }
                    }
                    .labelsHidden()
                }
                if !subjects.isEmpty {
                    Picker("துறை · Subject", selection: $filter.subject) {
                        Text("எல்லாத் துறைகளும் · All").tag(String?.none)
                        ForEach(subjects) { Text("\($0.title.line) (\($0.count.formatted()))").tag(String?.some($0.key)) }
                    }
                    .labelsHidden()
                }
                Menu {
                    Picker("நிலை · Status", selection: $filter.status) { ForEach(StatusFilter.allCases) { Text($0.title.line).tag($0) } }
                    labelMenu("வட்டாரம் · Region", "region")
                    labelMenu("சமயம் · Religion", "religion")
                    labelMenu("சமூகம் · Community", "community")
                    Toggle("படம் உள்ளவை · With a picture", isOn: $filter.withPicture)
                    Divider()
                    Button("வடிகட்டியை நீக்கு · Clear filters") { let t = filter.text; filter = page.filter ?? WordFilter(); filter.text = t }
                } label: {
                    Label(active == 0 ? "வடிகட்டு · Filter" : "வடிகட்டு · Filter (\(active))", systemImage: "line.3.horizontal.decrease.circle")
                }
                .fixedSize()
            }
            if let l = filter.label { Chip(text: l.value, icon: "tag", color: .peacock) }
        }
        .controlSize(.regular)
    }

    private var active: Int { [filter.status != .any, filter.label != nil, filter.withPicture].filter { $0 }.count }

    private func labelMenu(_ title: String, _ type: String) -> some View {
        let values = (try? model.library.labels(type)) ?? []
        return Menu(title) {
            Button("எல்லாம் · Any") { filter.label = nil }
            ForEach(values, id: \.self) { v in Button(v) { filter.label = WordLabel(type: type, value: v) } }
        }
        .disabled(values.isEmpty)
    }
}

// MARK: - Verbs

struct VerbsPage: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("verbPerson") private var person: Person = .he
    @State private var words: [Word] = []
    @State private var forms: [String: [Tense: String]] = [:]
    @State private var total = 0
    @State private var text = ""
    @State private var limit = 400
    private var selection: Binding<String?> { model.choice(on: .verbs) }

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    PageHeader(title: Page.verbs.title, note: "யார் செய்வது என்பதைத் தேர்ந்தெடுங்கள். Choose who is doing it; the endings change for he, she, it and others.")
                    HStack {
                        Picker("யார் · Who", selection: $person) { ForEach(Person.allCases) { Text($0.title.line).tag($0) } }.fixedSize()
                        TextField("வினை அல்லது English", text: $text).textFieldStyle(.roundedBorder)
                    }
                }
                .padding(12)
                Table(words, selection: selection) {
                    TableColumn("வினை · Verb") { w in Text(w.tamil).font(.system(size: 14, weight: .semibold)) }.width(min: 70, ideal: 105)
                    TableColumn("பொருள் · Meaning") { w in Text(w.english).lineLimit(1).foregroundStyle(.secondary) }.width(min: 80, ideal: 130)
                    TableColumn("இறந்த · Past") { w in cell(w, .past) }.width(min: 80, ideal: 115)
                    TableColumn("நிகழ் · Present") { w in cell(w, .present) }.width(min: 90, ideal: 130)
                    TableColumn("எதிர் · Future") { w in cell(w, .future) }.width(min: 80, ideal: 115)
                }
                ListFooter(shown: words.count, total: total, things: Bilingual("வினைகள்", "verbs"), limit: $limit)
            }
            .frame(minWidth: 440, idealWidth: 640, maxHeight: .infinity)
            Group {
                if let key = selection.wrappedValue, let word = try? model.library.word(key) { WordDetail(word: word).id(key) } else {
                    Empty(text: Bilingual("ஒரு வினையைத் தேர்ந்தெடுங்கள்", "Choose a verb to see every form"), icon: "figure.walk")
                }
            }
            .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: text) { limit = 400 }
        .task(id: "\(text)|\(person.rawValue)|\(limit)|\(model.version)") {
            try? await Task.sleep(for: .milliseconds(text.isEmpty ? 0 : 120))
            if Task.isCancelled { return }
            var f = WordFilter(text: text, kinds: [.verb]); f.status = .any
            model.attempt {
                let r = try model.library.search(f, limit: limit)
                words = r.words; total = r.total
                forms = try model.library.forms(of: words, person: person)
            }
        }
    }

    private func cell(_ w: Word, _ tense: Tense) -> some View { Text(forms[w.key]?[tense] ?? "–").font(.system(size: 13)) }
}

/// Every form of one verb.
struct VerbForms: View {
    let forms: [VerbForm]
    var highlight: VerbForm?
    var body: some View {
        let table = Dictionary(grouping: forms) { $0.person }
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            GridRow {
                Text("")
                ForEach(Tense.allCases) { TwoLines(text: $0.title, size: 12) }
            }
            ForEach(Person.allCases.filter { table[$0] != nil }) { p in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow(alignment: .firstTextBaseline) {
                    TwoLines(text: p.title, size: 12)
                    ForEach(Tense.allCases) { t in
                        let f = table[p]?.first { $0.tense == t }
                        Text(f?.text ?? "–").font(.system(size: 13.5, weight: f != nil && f == highlight ? .bold : .regular))
                            .foregroundStyle(f != nil && f == highlight ? Color.peacock : .primary).textSelection(.enabled)
                    }
                }
            }
        }
    }
}

// MARK: - Pictures

struct PicturesPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var kind: WordKind = .animal
    @State private var text = ""
    @State private var words: [Word] = []
    @State private var total = 0
    @State private var limit = 240
    private var selection: String? { model.selection[.pictures] }

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    PageHeader(title: Page.pictures.title, note: "படங்கள் விக்கிமீடியா காமன்சிலிருந்து வருகின்றன. Pictures come from Wikimedia Commons as you look, and then stay on this Mac. New ones can take a while.")
                    HStack {
                        Picker("வகை · Kind", selection: $kind) {
                            Text("விலங்குகள் · Animals").tag(WordKind.animal)
                            Text("தாவரங்கள் · Plants").tag(WordKind.plant)
                            Text("பொருள்கள் · Things").tag(WordKind.thing)
                            Text("இடங்கள் · Places").tag(WordKind.place)
                            Text("மனிதர்கள் · People").tag(WordKind.person)
                            Text("மற்றவை · Other").tag(WordKind.other)
                        }
                        .labelsHidden().fixedSize()
                        TextField("தேடு · Search", text: $text).textFieldStyle(.roundedBorder)
                    }
                }
                .padding(12)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12)], spacing: 12) {
                        ForEach(words) { w in
                            Button { model.selection[.pictures] = w.key } label: { PictureTile(word: w, chosen: selection == w.key) }.buttonStyle(.plain)
                        }
                    }
                    .padding(12)
                }
                .overlay { if words.isEmpty { Empty(text: Bilingual("படங்கள் இல்லை", "No pictures here"), icon: "photo") } }
                ListFooter(shown: words.count, total: total, things: Bilingual("படங்கள்", "pictures"), limit: $limit)
            }
            .frame(minWidth: 380, idealWidth: 620, maxHeight: .infinity)
            Group {
                if let key = selection, let word = try? model.library.word(key) { WordDetail(word: word).id(key) } else {
                    Empty(text: Bilingual("ஒரு படத்தைத் தேர்ந்தெடுங்கள்", "Choose a picture to see the word"), icon: "photo")
                }
            }
            .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: "\(text)|\(kind.rawValue)") { limit = 240 }
        .task(id: "\(text)|\(kind.rawValue)|\(limit)|\(model.version)") {
            try? await Task.sleep(for: .milliseconds(text.isEmpty ? 0 : 150))
            if Task.isCancelled { return }
            model.attempt {
                let r = try model.library.search(WordFilter(text: text, kinds: [kind], withPicture: true), limit: limit)
                words = r.words; total = r.total
            }
        }
    }
}

struct PictureTile: View {
    let word: Word, chosen: Bool
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.frame(height: 120).overlay {
                if !word.picture.isEmpty {
                    CommonsPicture(file: word.picture, width: (try? model.library.credit(for: word.picture))?.width ?? 0, size: .small, fill: true)
                } else if let own = try? model.library.media(for: word).first(where: { $0.type == .picture }), let image = NSImage(contentsOf: own.file) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                }
            }
            .clipped()
            VStack(alignment: .leading, spacing: 1) {
                Text(word.tamil).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(word.english).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 8).padding(.bottom, 8)
        }
        .background(Color(nsColor: .controlBackgroundColor)).clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(chosen ? Color.peacock : Color(nsColor: .separatorColor), lineWidth: chosen ? 2 : 1))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
