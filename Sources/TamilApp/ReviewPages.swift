import PDFKit
import SwiftUI
import TamilCore

// MARK: - Authors

/// Step 3A: an author corrects a word, matches it to English and scientific names, and decides.
struct ReviewForm: View {
    let original: Word
    var done: () -> Void = {}
    @EnvironmentObject private var model: AppModel
    @State private var word: Word
    @State private var note = ""
    @State private var sendTo: ExpertGroup?
    @State private var species: SpeciesName?
    @State private var speciesMessage = ""
    @State private var checking = false

    init(word: Word, done: @escaping () -> Void = {}) { original = word; self.done = done; _word = State(initialValue: word) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text(original.tamil).font(.system(size: 26, weight: .bold))
                    Chip(text: original.status.title.line, icon: original.status.icon, color: original.status.color)
                    Spacer()
                    if !original.addedBy.isEmpty { Text("சேர்த்தவர் · Added by \(original.addedBy)").font(.caption).foregroundStyle(.secondary) }
                }
                if original.status == .certified {
                    Notice(text: Bilingual("வல்லுநர் கையொப்பமிட்ட சொல். மாற்றினால் அந்த ஒப்புதல் ரத்தாகி, மீண்டும் வல்லுநருக்குச் செல்லும்.", "An expert has signed this word. If you change it, that approval is cancelled and the word goes back to the experts."), color: .orange)
                }
                Panel(title: Bilingual("சொல்லும் பொருளும்", "Word and meaning")) { WordFields(word: $word, forAuthor: true); StandardWordPicker(word: $word) }
                Panel(title: Bilingual("ஆங்கில, அறிவியல் பெயருடன் பொருத்து", "Match to English and scientific names")) { matching }
                Panel(title: Bilingual("முடிவு", "Decision")) { decision }
            }
            .padding(18)
        }
    }

    @ViewBuilder private var matching: some View {
        HStack {
            TextField("Scientific name, e.g. Azadirachta indica", text: $word.scientific).textFieldStyle(.roundedBorder).italic(!word.scientific.isEmpty)
            Button("GBIF-இல் சரிபார் · Check with GBIF") { Task { await check() } }.disabled(TamilText.tidy(word.scientific).isEmpty || checking)
            if checking { ProgressView().controlSize(.small) }
        }
        if let s = species {
            HStack {
                Image(systemName: s.exact ? "checkmark.circle.fill" : "questionmark.circle.fill").foregroundStyle(s.exact ? .green : .orange)
                VStack(alignment: .leading) {
                    Text(s.name).italic()
                    Text("\(s.kingdom), \(s.family) · \(s.rank), \(s.status)" + (s.exact ? "" : " · close match, please check the spelling")).font(.caption).foregroundStyle(.secondary)
                }
                if let page = s.page { Link("GBIF", destination: page).font(.caption) }
            }
        } else if !speciesMessage.isEmpty { Text(speciesMessage).font(.callout).foregroundStyle(Color.brick) }
        Text("பெயர் மட்டும் gbif.org-க்கு அனுப்பப்படும். Only the scientific name is sent to gbif.org.").font(.caption).foregroundStyle(.secondary)
        let matches = (try? model.library.suggestions(for: word)) ?? []
        if !matches.isEmpty {
            Divider()
            Text("அகராதியில் ஒத்த சொற்கள் · Similar entries in the dictionary").font(.caption).foregroundStyle(.secondary)
            ForEach(matches.prefix(6)) { m in
                HStack(alignment: .firstTextBaseline) {
                    Text(m.tamil).fontWeight(.semibold); Text(m.english).foregroundStyle(.secondary).lineLimit(1); Text(m.scientific).italic().foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button("பயன்படுத்து · Use") {
                        if !m.scientific.isEmpty { word.scientific = m.scientific }
                        for s in m.subjects where !word.subjects.contains(s) { word.subjects.append(s) }
                        if word.english.isEmpty { word.english = m.english }
                        if word.explanation.isEmpty { word.explanation = m.explanation }
                        if word.picture.isEmpty { word.picture = m.picture }
                    }
                    .controlSize(.small).help("Copies its scientific name, subjects, explanation and picture into empty fields")
                }
            }
        }
    }

    @ViewBuilder private var decision: some View {
        Field(label: Bilingual("குறிப்பு (திருப்பி அனுப்பும்போது கட்டாயம்)", "Note. Needed when you send a word back.")) { TextField("", text: $note).textFieldStyle(.roundedBorder) }
        Field(label: Bilingual("ஒப்புதலுக்குப் பிறகு அனுப்பு", "After approval, send to")) {
            Picker("", selection: $sendTo) {
                Text("யாருக்கும் இல்லை; அன்றாடச் சொல் · Nobody, it is an everyday word").tag(ExpertGroup?.none)
                ForEach(ExpertGroup.allCases) { Text("\($0.title.line) experts").tag(ExpertGroup?.some($0)) }
            }
            .labelsHidden()
        }
        HStack {
            Button { approve() } label: { Label("ஒப்புதல் அளி · Approve", systemImage: "checkmark") }.buttonStyle(.borderedProminent)
            Button { act { try model.library.sendBack(original, by: $0, note: note) } } label: { Label("திருப்பி அனுப்பு · Send back", systemImage: "arrow.uturn.left") }.disabled(original.status == .unreviewed)
            Button(role: .destructive) { act { try model.library.reject(original, by: $0, note: note) } } label: { Label("நிராகரி · Reject", systemImage: "xmark") }
        }
    }

    private func approve() {
        act { who in
            let w = try model.library.approve(word, by: who, note: TamilText.tidy(note))
            if let sendTo, w.status == .approved || w.status == .assigned { try model.library.assign(w, to: sendTo, by: who) }
        }
    }

    private func act(_ work: (Profile) throws -> Void) {
        guard let who = model.profile else { return }
        if model.attempt({ try work(who) }) != nil { model.changed(); done() }
    }

    private func check() async {
        checking = true; species = nil; speciesMessage = ""
        if let found = await model.attempt({ try await SpeciesName.look(up: TamilText.tidy(word.scientific)) }) {
            species = found
            if found == nil { speciesMessage = "GBIF-இல் இந்தப் பெயர் இல்லை. GBIF does not know this name. Please check the spelling." }
        }
        checking = false
    }
}

struct ReviewSheet: View {
    let word: Word
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ReviewForm(word: word) { dismiss() }.frame(width: 780, height: 700)
            .safeAreaInset(edge: .bottom) { HStack { Spacer(); Button("மூடு · Close") { dismiss() }.keyboardShortcut(.cancelAction) }.padding(12).background(.bar) }
    }
}

struct AuthorPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var showApproved = false
    private var selection: Binding<String?> { model.choice(on: .author) }

    var body: some View {
        if model.profile?.role != .author {
            NeedsRole(role: .author, note: Bilingual("சொற்களைச் சரிபார்க்க ஆசிரியர் பயனராக மாறுங்கள்.", "Switch to an author profile to review words."))
        } else {
            let queue = model.attempt { showApproved ? try model.library.approvedWaitingForGroup() : try model.library.authorQueue() } ?? []
            HSplitView {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        TwoLines(text: Page.author.title, size: 18)
                        Picker("", selection: $showApproved) {
                            Text("காத்திருப்பவை · Waiting").tag(false)
                            Text("ஒப்புதல் பெற்றவை · Approved").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                        Text("அகராதியின் எந்தச் சொல்லையும் அதன் பக்கத்தில் “ஆய்வு செய்” அழுத்திச் சரிபார்க்கலாம். You can also review any dictionary word: open it and press Review.").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    Divider()
                    List(queue, selection: selection) { WordRow(word: $0).tag($0.key) }.listStyle(.inset)
                        .overlay { if queue.isEmpty { Empty(text: Bilingual("எதுவும் காத்திருக்கவில்லை", "Nothing is waiting"), icon: "checkmark.circle") } }
                }
                .frame(minWidth: 280, idealWidth: 320, maxWidth: 440, maxHeight: .infinity)
                Group {
                    if let w = queue.first(where: { $0.key == selection.wrappedValue }) { ReviewForm(word: w) { selection.wrappedValue = nil }.id("\(w.key)\(model.version)") } else {
                        Empty(text: Bilingual("ஒரு சொல்லைத் தேர்ந்தெடுங்கள்", "Choose a word to review"), icon: "pencil.and.list.clipboard")
                    }
                }
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct NeedsRole: View {
    let role: Role, note: Bilingual
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.questionmark").font(.system(size: 38, weight: .light)).foregroundStyle(.tertiary)
            VStack(spacing: 2) { Text(note.tamil).font(.system(size: 15, weight: .medium)); Text(note.english).foregroundStyle(.secondary) }
            ForEach(model.profiles.filter { $0.role == role }) { p in Button("\(p.name) · \(p.role.title.english)\(p.group.map { ", " + $0.title.english } ?? "")") { model.page = .profiles } }
            Button("பயனர்களைத் திற · Open profiles") { model.page = .profiles }.buttonStyle(.borderedProminent)
        }
        .padding(30).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Experts

/// Step 3B: experts see only the words an author sent to their field, and sign the ones they approve.
struct ExpertPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var chosen: Set<String> = []
    @State private var pin = ""
    @State private var note = ""
    @State private var made: Certificate?
    private var selection: Binding<String?> { model.choice(on: .expert) }

    var body: some View {
        if let who = model.profile, who.role == .expert, let group = who.group {
            let queue = model.attempt { try model.library.expertQueue(group) } ?? []
            HSplitView {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        TwoLines(text: Page.expert.title, size: 18)
                        Chip(text: group.title.line, icon: "book", color: .peacock)
                        Text("நீங்கள் ஒப்புக்கொள்ளும் சொற்களைக் குறியிட்டுக் கையொப்பமிடுங்கள். Tick the words you approve, then sign.").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    Divider()
                    List(queue, selection: selection) { w in
                        HStack(alignment: .firstTextBaseline) {
                            Toggle("", isOn: Binding { chosen.contains(w.key) } set: { if $0 { chosen.insert(w.key) } else { chosen.remove(w.key) } }).labelsHidden().accessibilityLabel("Approve \(w.english)")
                            WordRow(word: w)
                        }
                        .tag(w.key)
                    }
                    .listStyle(.inset)
                    .overlay { if queue.isEmpty { Empty(text: Bilingual("உங்கள் துறைக்கு எதுவும் காத்திருக்கவில்லை", "Nothing is waiting for your field"), icon: "checkmark.circle") } }
                    Divider()
                    signing(who, queue)
                }
                .frame(minWidth: 330, idealWidth: 370, maxWidth: 480, maxHeight: .infinity)
                Group {
                    if let w = queue.first(where: { $0.key == selection.wrappedValue }) {
                        VStack(spacing: 0) {
                            WordDetail(word: w).id("\(w.key)\(model.version)")
                            Divider()
                            HStack {
                                TextField("என்ன மாற்ற வேண்டும்? · What should change?", text: $note).textFieldStyle(.roundedBorder)
                                Button { if model.attempt({ try model.library.sendBack(w, by: who, note: note) }) != nil { note = ""; chosen.remove(w.key); model.changed() } } label: { Label("திருப்பி அனுப்பு · Send back", systemImage: "arrow.uturn.left") }
                            }
                            .padding(12)
                        }
                    } else { Empty(text: Bilingual("ஒரு சொல்லைத் தேர்ந்தெடுங்கள்", "Choose a word to read it"), icon: "checkmark.seal") }
                }
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            NeedsRole(role: .expert, note: Bilingual("கையொப்பமிட வல்லுநர் பயனராக மாறுங்கள்.", "Switch to an expert profile to review and sign."))
        }
    }

    private func signing(_ who: Profile, _ queue: [Word]) -> some View {
        let ready = queue.filter { chosen.contains($0.key) }
        return VStack(alignment: .leading, spacing: 8) {
            Notice(text: Notice.notOfficial)
            if let made {
                Notice(text: Bilingual("சான்று \(made.number) உருவாக்கப்பட்டது.", "Certificate \(made.number) was created."), icon: "checkmark.seal.fill", color: .green)
                Button("சான்றைத் திற · Open the certificate") { model.selection[.certificates] = made.number; model.page = .certificates }
            }
            HStack {
                Button(ready.count == queue.count && !queue.isEmpty ? "குறிகளை நீக்கு · Untick all" : "அனைத்தும் · Tick all") { chosen = ready.count == queue.count ? [] : Set(queue.map(\.key)) }.disabled(queue.isEmpty)
                SecureField("PIN", text: $pin).textFieldStyle(.roundedBorder).frame(width: 90)
            }
            Button {
                if let c = model.attempt({ try model.library.certify(ready, by: who, pin: pin) }) { made = c; chosen = []; model.changed() }
                pin = ""
            } label: { Label("ஒப்புதல் அளித்துக் கையொப்பமிடு · Approve and sign (\(ready.count))", systemImage: "signature").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).disabled(ready.isEmpty || pin.isEmpty)
        }
        .padding(12)
    }
}

// MARK: - Certificates

struct PDFPreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView { let v = PDFView(); v.autoScales = true; v.displayMode = .singlePageContinuous; v.document = PDFDocument(url: url); return v }
    func updateNSView(_ v: PDFView, context: Context) { if v.document?.documentURL != url { v.document = PDFDocument(url: url); v.autoScales = true } }
}

struct CertificatesPage: View {
    @EnvironmentObject private var model: AppModel
    private var selection: Binding<String?> { model.choice(on: .certificates) }
    var body: some View {
        let all = model.attempt { try model.library.certificates() } ?? []
        HSplitView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) { TwoLines(text: Page.certificates.title, size: 18); Notice(text: Notice.notOfficial) }.padding(12)
                Divider()
                List(all, selection: selection) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.number).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                        Text("\(c.expert), \(c.group.title.english)").font(.system(size: 12))
                        let valid = (try? model.library.stillValid(c)) ?? 0
                        Text("\(c.at.formatted(date: .abbreviated, time: .omitted)) · \(valid) of \(c.words) words still match").font(.caption).foregroundStyle(valid == c.words ? Color.secondary : Color.orange)
                    }
                    .padding(.vertical, 3).tag(c.number)
                }
                .listStyle(.inset)
                .overlay { if all.isEmpty { Empty(text: Bilingual("சான்றுகள் இன்னும் இல்லை", "No certificates yet"), icon: "doc.richtext") } }
            }
            .frame(minWidth: 280, idealWidth: 320, maxWidth: 420, maxHeight: .infinity)
            Group {
                if let c = all.first(where: { $0.number == selection.wrappedValue }), FileManager.default.fileExists(atPath: c.file.path) {
                    VStack(spacing: 0) {
                        HStack {
                            Button { NSWorkspace.shared.open(c.file) } label: { Label("Preview-இல் திற · Open in Preview to print", systemImage: "printer") }
                            ShareLink(item: c.file) { Label("பகிர் · Share", systemImage: "square.and.arrow.up") }
                            Button { NSWorkspace.shared.activateFileViewerSelecting([c.file]) } label: { Label("Finder", systemImage: "folder") }
                            Spacer()
                        }
                        .padding(10)
                        PDFPreview(url: c.file)
                    }
                } else { Empty(text: Bilingual("ஒரு சான்றைத் தேர்ந்தெடுங்கள்", "Choose a certificate to see it"), icon: "doc.richtext") }
            }
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
