import SwiftUI
import TamilCore
import UniformTypeIdentifiers

struct TranslatePage: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("direction") private var direction: Direction = .toTamil
    @State private var input = ""
    @State private var output = ""
    @State private var words: [Word] = []
    @State private var terms: [FoundTerm] = []
    @State private var picture: NSImage?
    @State private var busy: Bilingual?
    @State private var choosing = false
    @State private var dropping = false
    /// Filled in only for the README pictures.
    var sample: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: Page.translate.title, note: "இணையம் தேவையில்லை; எல்லாம் இந்த மேக்கிலேயே நடக்கும். Works without the internet. Your text and pictures never leave this Mac.")
                if !model.translator.isInstalled {
                    Notice(text: Bilingual("மொழிபெயர்ப்பி இன்னும் நிறுவப்படவில்லை.", "The translator is not installed yet. In Terminal, run ./setup.sh in the project folder. The dictionary below already works."), icon: "arrow.down.circle", color: .orange)
                }
                controls
                HStack(alignment: .top, spacing: 14) {
                    box(direction == .toTamil ? Bilingual("ஆங்கிலம்", "English") : Bilingual("தமிழ்", "Tamil")) {
                        TextEditor(text: $input).font(.system(size: 15)).scrollContentBackground(.hidden).frame(minHeight: 170)
                            .overlay(alignment: .topLeading) {
                                if input.isEmpty { Text("இங்கே எழுதுங்கள், அல்லது ஒரு படத்தை இழுத்து விடுங்கள்\nType here, or drop a picture").foregroundStyle(.tertiary).padding(.leading, 6).allowsHitTesting(false) }
                            }
                    }
                    box(direction == .toTamil ? Bilingual("தமிழ்", "Tamil") : Bilingual("ஆங்கிலம்", "English")) {
                        ScrollView {
                            Text(output.isEmpty ? " " : output).font(.system(size: 15)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5)
                        }
                        .frame(minHeight: 170)
                        .overlay { if let busy { VStack { ProgressView(); Text(busy.line).font(.caption).foregroundStyle(.secondary) } } }
                    }
                }
                HStack {
                    Button { Task { await translate() } } label: { Label("மொழிபெயர் · Translate", systemImage: "arrow.right.circle.fill") }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.return).disabled(TamilText.tidy(input).isEmpty || busy != nil)
                    Text("⌘↩").font(.caption).foregroundStyle(.tertiary)
                    Spacer()
                    Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(output, forType: .string) } label: { Label("நகலெடு · Copy", systemImage: "doc.on.doc") }.disabled(output.isEmpty)
                    Button { Sound.shared.speak(direction == .toTamil ? output : input) } label: { Label("தமிழைக் கேள் · Hear the Tamil", systemImage: "speaker.wave.2") }
                        .disabled(!Sound.hasTamilVoice || !TamilText.hasTamil(direction == .toTamil ? output : input))
                }
                Notice(text: Notice.notForSafety)
                if let picture {
                    Panel(title: Bilingual("படம்", "Picture")) { Image(nsImage: picture).resizable().scaledToFit().frame(maxHeight: 220, alignment: .leading).clipShape(RoundedRectangle(cornerRadius: 6)) }
                }
                if !words.isEmpty {
                    Panel(title: Bilingual("அகராதியில்", "In the dictionary")) { ForEach(words) { w in FoundRow(word: w) } }
                }
                if !terms.isEmpty {
                    Panel(title: Bilingual("கலைச்சொற்களைச் சரிபார்க்கவும்", "Check the technical terms")) {
                        Text("இந்த உரையில் உள்ள துறைச் சொற்களுக்கு அகராதி தரும் சொற்கள். What the dictionary gives for the technical terms in this text.").font(.caption).foregroundStyle(.secondary)
                        ForEach(terms) { t in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(t.text).font(.system(size: 13, weight: .medium)).frame(width: 170, alignment: .leading)
                                Flow { ForEach(t.words) { w in Button(TamilText.hasTamil(t.text) ? w.english : w.tamil) { model.open(w) }.buttonStyle(.bordered).controlSize(.small) } }
                            }
                        }
                    }
                }
            }
            .padding(20).frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .overlay { if dropping { RoundedRectangle(cornerRadius: 12).stroke(Color.peacock, style: StrokeStyle(lineWidth: 3, dash: [8])).padding(8) } }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }) else { return false }
            Task { await read(url) }
            return true
        } isTargeted: { dropping = $0 }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image]) { r in
            if case .success(let url) = r { Task { let ok = url.startAccessingSecurityScopedResource(); await read(url); if ok { url.stopAccessingSecurityScopedResource() } } }
        }
        .onChange(of: input) { old, new in
            if let picture = Pictures.dropped(old, new) { Task { await read(picture) }; return }
            if let d = Direction.suited(to: new), d != direction { direction = d; output = "" }
            words = TamilText.words(in: new).count <= 3 ? (try? model.library.lookUp(new)) ?? [] : []
        }
        .task { if let sample, input.isEmpty { input = sample; await translate() } }
    }

    private var controls: some View {
        HStack {
            Picker("திசை · Direction", selection: $direction) { ForEach(Direction.allCases) { Text($0.title.line).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
            Button { if !output.isEmpty { (input, output) = (output, "") }; direction = direction == .toTamil ? .toEnglish : .toTamil } label: { Image(systemName: "arrow.left.arrow.right") }.help("மாற்று · Swap")
            Spacer()
            Button { choosing = true } label: { Label("படம் திற · Open a picture", systemImage: "photo") }
            Button { pastePicture() } label: { Label("படம் ஒட்டு · Paste a picture", systemImage: "doc.on.clipboard") }
        }
        .disabled(busy != nil)
    }

    private func box<C: View>(_ title: Bilingual, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.line).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            content().padding(8).background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
        }
        .frame(maxWidth: .infinity)
    }

    private func translate() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        terms = (try? model.library.terms(in: text)) ?? []
        words = TamilText.words(in: text).count <= 3 ? (try? model.library.lookUp(text)) ?? [] : []
        // The translator is weak on single words, so the dictionary answers first.
        if TamilText.isSingleWord(text), let best = words.first {
            output = best.matched == nil || direction == .toTamil ? (direction == .toTamil ? best.tamil : best.english) : "\(best.english) (\(best.matched!.tense.title.english.lowercased()), \(best.matched!.person.title.english.lowercased()))"
            terms = []
            return
        }
        busy = Bilingual("மொழிபெயர்க்கிறது…", "Translating…")
        if let r = await model.attempt({ try await model.translator.translate(text, direction) }) { output = r }
        busy = nil
    }

    private func read(_ url: URL) async {
        picture = NSImage(contentsOf: url); input = ""; output = ""
        busy = Bilingual("படத்தை வாசிக்கிறது…", "Reading the picture…")
        let direction = direction
        let text = await model.attempt { direction == .toEnglish ? try await model.translator.readTamil(url) : try await ImageText.english(in: url) }
        busy = nil
        guard let text else { return }
        if text.isEmpty { model.problem = "படத்தில் எழுத்து கிடைக்கவில்லை. No \(direction == .toEnglish ? "Tamil" : "English") text was found. Check the direction at the top, or try a sharper picture."; return }
        input = text
        await translate()
    }

    private func pastePicture() {
        guard let image = NSImage(pasteboard: .general), let data = image.tiffRepresentation, let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else {
            model.problem = "நகலெடுத்த படம் எதுவும் இல்லை. There is no copied picture. Copy one first, or press Control-Shift-Command-4 to capture part of the screen."
            return
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "tamil-pasted.png")
        if model.attempt({ try png.write(to: url) }) != nil { Task { await read(url); try? FileManager.default.removeItem(at: url) } }
    }
}

struct FoundRow: View {
    let word: Word
    @EnvironmentObject private var model: AppModel
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(word.tamil) { model.open(word) }.buttonStyle(.link).font(.system(size: 15, weight: .semibold))
            if let m = word.matched { Text("\(m.text): \(m.tense.title.english.lowercased()), \(m.person.title.english.lowercased())").font(.caption).foregroundStyle(Color.peacock) }
            Text(word.english).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            if let s = model.library.subjects.first(where: { $0.key == word.subjects.first }) { Chip(text: s.title.line) }
        }
    }
}
