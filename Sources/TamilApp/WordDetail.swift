import SwiftUI
import TamilCore
import UniformTypeIdentifiers

/// Everything the app knows about one word.
struct WordDetail: View {
    let word: Word
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var sound = Sound.shared
    @State private var choosingMedia = false
    @State private var busy = false
    @State private var credit = ""
    @State private var reviewing = false
    @State private var addingRegional = false

    private var forms: [VerbForm] { (try? model.library.forms(of: word)) ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                status
                meaning
                media
                if !forms.isEmpty { Panel(title: Bilingual("காலங்கள்", "Tenses")) { VerbForms(forms: forms, highlight: word.matched) } }
                pair
                usage
                regional
                history
                source
            }
            .padding(18)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .fileImporter(isPresented: $choosingMedia, allowedContentTypes: [.image, .audio, .movie]) { r in
            if case .success(let url) = r { add(url) } else if case .failure(let e) = r { model.problem = e.localizedDescription }
        }
        .sheet(isPresented: $reviewing) { ReviewSheet(word: word) }
        .sheet(isPresented: $addingRegional) { AddWordSheet(standard: word) }
    }

    // MARK: Parts

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(word.tamil).font(.system(size: 34, weight: .bold)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Button { sound.speak(word.tamil) } label: { Image(systemName: "speaker.wave.2.fill").font(.system(size: 17)) }
                    .buttonStyle(.borderless).help("உச்சரிப்பைக் கேள் · Hear it (computer voice)").disabled(!Sound.hasTamilVoice)
                    .accessibilityLabel("Hear this word")
            }
            if !word.roman.isEmpty { Text(word.roman).font(.system(size: 15).italic()).foregroundStyle(.secondary).textSelection(.enabled) }
            Flow {
                Chip(text: word.kind.title.line, color: .peacock)
                if word.gender != .none { Chip(text: word.gender.title.line, icon: word.gender == .female ? "figure.stand.dress" : "figure.stand", color: .purple) }
                ForEach(word.subjects, id: \.self) { key in
                    if let s = model.library.subjects.first(where: { $0.key == key }) { Chip(text: s.title.line, icon: "book") }
                }
            }
        }
    }

    @ViewBuilder private var status: some View {
        let check = (try? model.library.check(word)) ?? .none
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Chip(text: word.status.title.line, icon: word.status.icon, color: word.status.color)
                if !word.addedBy.isEmpty { Text("சேர்த்தவர் · Added by \(word.addedBy)").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if model.profile?.role == .author { Button("ஆய்வு செய் · Review") { reviewing = true } }
            }
            switch check {
            case .none: EmptyView()
            case .valid(let number, let expert, let qualification, let date):
                Notice(text: Bilingual("\(expert) (\(qualification)) ஆய்வு செய்து கையொப்பமிட்டார். அதிகாரப்பூர்வச் சான்று அல்ல.",
                                       "Reviewed and signed by \(expert), \(date.formatted(date: .abbreviated, time: .omitted)), certificate \(number). Not an official certification."), icon: "checkmark.seal.fill", color: .green)
            case .changed(let number):
                Notice(text: Bilingual("கையொப்பமிட்ட பிறகு இந்தச் சொல் மாற்றப்பட்டது. சான்று \(number) இனி இதற்குப் பொருந்தாது.",
                                       "This word was changed after it was signed. Certificate \(number) no longer covers it."))
            }
        }
    }

    private var meaning: some View {
        Panel(title: Bilingual("பொருள்", "Meaning")) {
            if !word.meanings.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(word.meanings.enumerated()), id: \.offset) { i, m in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if word.meanings.count > 1 { Text("\(i + 1).").foregroundStyle(.tertiary).monospacedDigit() }
                            Text(m).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.system(size: 14)).textSelection(.enabled)
            }
            if word.allTamil.count > 1 {
                Text("வேறு தமிழ்ச் சொற்கள் · Other Tamil words").font(.caption).foregroundStyle(.secondary)
                Flow { ForEach(word.allTamil.dropFirst(), id: \.self) { t in Button(t) { model.open({ var w = Word(); w.tamil = t; return w }()) }.buttonStyle(.bordered).controlSize(.small) } }
            }
            if !word.explanation.isEmpty {
                Divider()
                Text(word.explanation).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if !word.scientific.isEmpty {
                Divider()
                HStack {
                    Text("அறிவியல் பெயர் · Scientific name").font(.caption).foregroundStyle(.secondary)
                    Text(word.scientific).italic().textSelection(.enabled)
                    if let url = URL(string: "https://www.gbif.org/species/search?q=" + (word.scientific.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) {
                        Link("GBIF", destination: url).font(.caption)
                    }
                }
            }
        }
    }

    private var media: some View {
        let items = (try? model.library.media(for: word)) ?? []
        let recordings = (try? model.library.recordings(for: word.tamil)) ?? []
        return Panel(title: Bilingual("படம், ஒலி, காணொளி", "Pictures, sound and video")) {
            if !word.picture.isEmpty {
                let c = try? model.library.credit(for: word.picture)
                CommonsPicture(file: word.picture, width: c?.width ?? 0, size: .large).frame(maxWidth: .infinity, maxHeight: 300, alignment: .leading).clipShape(RoundedRectangle(cornerRadius: 8))
                if let c { CreditLine(artist: c.artist, licence: c.licence, licenceURL: c.licenceURL, page: c.page) }
            }
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    switch item.type {
                    case .picture: if let i = NSImage(contentsOf: item.file) { Image(nsImage: i).resizable().scaledToFit().frame(maxHeight: 300, alignment: .leading).clipShape(RoundedRectangle(cornerRadius: 8)) }
                    case .video: Video(url: item.file).frame(height: 240).clipShape(RoundedRectangle(cornerRadius: 8))
                    case .audio: Button { model.attempt { try sound.play(item.file) } } label: { Label("ஒலிப்பதிவு · Recording", systemImage: sound.playing == item.file ? "waveform" : "play.circle.fill") }
                    }
                    HStack {
                        Text([item.credit, item.addedBy.isEmpty ? "" : "Added by \(item.addedBy)"].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        Button("நீக்கு · Remove", role: .destructive) { model.attempt { try model.library.removeMedia(item) }; model.changed() }.buttonStyle(.link).font(.caption)
                    }
                }
            }
            ForEach(recordings) { r in
                HStack {
                    Button {
                        Task { await model.attempt { if let u = Commons.address(for: r.file) { try sound.play(try await Commons.fetch(u, into: model.library.folder.appending(path: "Pictures"), first: true)) } } }
                    } label: { Label("\(r.speaker)", systemImage: "play.circle.fill") }
                        .help("மனிதக் குரல் · A person's voice, from Lingua Libre")
                    CreditLine(artist: "Lingua Libre", licence: r.licence, licenceURL: r.licenceURL, page: Commons.page(for: r.file))
                }
            }
            HStack {
                Button { if model.profile == nil { model.page = .profiles } else { choosingMedia = true } } label: { Label("கோப்பு சேர் · Add a file", systemImage: "plus") }
                Button { Task { await record() } } label: {
                    Label(sound.recording ? "நிறுத்திச் சேமி · Stop and save" : "பதிவு செய் · Record", systemImage: sound.recording ? "stop.circle.fill" : "mic")
                }
                .tint(sound.recording ? .brick : nil)
                if busy { ProgressView().controlSize(.small) }
            }
            .disabled(busy)
            Text("படம், ஒலி, அல்லது 60 வினாடி வரை காணொளி. Pictures, sounds, or videos up to 60 seconds. They stay on this Mac.").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// - Parameter temporary: true for a new recording, which is not needed any more once the app has its copy.
    private func add(_ url: URL, temporary: Bool = false) {
        guard let who = model.profile else { model.page = .profiles; return }
        busy = true
        Task {
            let access = url.startAccessingSecurityScopedResource()
            await model.attempt { try await model.library.addMedia(url, to: word, by: who) }
            if access { url.stopAccessingSecurityScopedResource() }
            if temporary { try? FileManager.default.removeItem(at: url) }
            busy = false; model.changed()
        }
    }

    private func record() async {
        guard model.profile != nil else { model.page = .profiles; return }
        if sound.recording { if let url = sound.finishRecording() { add(url, temporary: true) } } else { await model.attempt { try await sound.startRecording() } }
    }

    @ViewBuilder private var pair: some View {
        if let p = try? model.library.pair(for: word.tamil), word.kind == p.kind {
            Panel(title: Bilingual("ஆண், பெண் சொற்கள்", "Male and female words")) {
                HStack(spacing: 24) {
                    ForEach([(Gender.male, p.male, p.maleEnglish), (.female, p.female, p.femaleEnglish)], id: \.1) { gender, tamil, english in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(gender.title.line).font(.caption).foregroundStyle(.secondary)
                            Text(tamil).font(.system(size: 17, weight: tamil == word.tamil ? .bold : .medium))
                            Text(english).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if !p.common.isEmpty, p.common != p.male, p.common != p.female {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("இருபாலும் · Either").font(.caption).foregroundStyle(.secondary)
                            Text(p.common).font(.system(size: 17, weight: .medium))
                            Text(p.english).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if word.status == .unreviewed { Text("இது ஒரு வரைவு; சரிபார்க்கவும். This pair is a draft made for this app. Please check it.").font(.caption).foregroundStyle(.orange) }
            }
        }
    }

    @ViewBuilder private var usage: some View {
        let places = [word.locality, word.region, word.country].filter { !$0.isEmpty }.joined(separator: ", ")
        let dictionary = word.labels.map { ($0.type, $0.value) }
        if !places.isEmpty || !word.religion.isEmpty || !word.community.isEmpty || !dictionary.isEmpty || !word.note.isEmpty || !word.standardTamil.isEmpty {
            Panel(title: Bilingual("எங்கே, யார் பயன்படுத்துகிறார்கள்", "Where and by whom it is used")) {
                Flow {
                    if !places.isEmpty { Chip(text: places, icon: "mappin", color: .peacock) }
                    if !word.religion.isEmpty { Chip(text: word.religion, icon: "building.columns", color: .indigo) }
                    if !word.community.isEmpty { Chip(text: word.community, icon: "person.3", color: .brown) }
                    ForEach(dictionary, id: \.1) { type, value in Chip(text: value, icon: type == "region" ? "mappin" : type == "religion" ? "building.columns" : "person.3", color: .peacock) }
                }
                if !word.standardTamil.isEmpty {
                    HStack {
                        Text("பொதுத் தமிழில் · Standard Tamil").font(.caption).foregroundStyle(.secondary)
                        Button(word.standardTamil) { if let w = try? model.library.word(word.standardKey) { model.open(w) } }.buttonStyle(.link)
                    }
                }
                if !word.note.isEmpty { Text(word.note).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    @ViewBuilder private var regional: some View {
        let versions = (try? model.library.regionalVersions(of: word)) ?? []
        Panel(title: Bilingual("வட்டார வழக்குகள்", "How other places say it")) {
            ForEach(versions) { v in
                HStack {
                    Button(v.tamil) { model.open(v) }.buttonStyle(.link).font(.system(size: 14, weight: .semibold))
                    Text([v.region, v.religion, v.community].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    Image(systemName: v.status.icon).foregroundStyle(v.status.color).imageScale(.small).help(v.status.title.line)
                }
            }
            Button { if model.profile == nil { model.page = .profiles } else { addingRegional = true } } label: { Label("உங்கள் ஊர்ச் சொல்லைச் சேர் · Add your local word", systemImage: "plus") }
        }
    }

    @ViewBuilder private var history: some View {
        let notes = (try? model.library.notes(for: word)) ?? []
        if !notes.isEmpty {
            Panel(title: Bilingual("ஆய்வு வரலாறு", "Review history")) {
                ForEach(notes) { n in
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(n.who): \(n.action)").font(.system(size: 12, weight: .medium))
                        if !n.note.isEmpty { Text(n.note).font(.system(size: 12)) }
                        Text(n.at.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder private var source: some View {
        if let s = Source.all.first(where: { $0.key == word.source }) {
            HStack(spacing: 6) {
                Text("மூலம் · Source:")
                if let url = s.link(word.page) { Link(s.name, destination: url) } else { Text(s.name) }
                Text("(\(s.licence))")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct CreditLine: View {
    let artist: String, licence: String, licenceURL: String, page: URL?
    var body: some View {
        HStack(spacing: 5) {
            Text(artist.isEmpty ? "Wikimedia Commons" : artist).lineLimit(1)
            if let u = URL(string: licenceURL), !licenceURL.isEmpty { Link(licence, destination: u) } else { Text(licence) }
            if let page { Link("Commons", destination: page) }
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}
