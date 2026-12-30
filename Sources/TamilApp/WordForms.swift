import SwiftUI
import TamilCore

/// The fields people fill in. The same form is used for adding a word and for an author's corrections.
struct WordFields: View {
    @Binding var word: Word
    var forAuthor = false
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                Field(label: Bilingual("தமிழ்ச் சொல்", "Tamil word"), required: true) { TextField("எ.கா. மல்லாட்டை", text: $word.tamil).font(.system(size: 16)) }
                Field(label: Bilingual("ஆங்கிலப் பொருள்", "English meaning"), required: true) { TextField("e.g. groundnut", text: $word.english).font(.system(size: 16)) }
            }
            Field(label: Bilingual("விளக்கம்", "Explanation, in Tamil or English")) {
                TextEditor(text: $word.explanation).font(.system(size: 13)).scrollContentBackground(.hidden).padding(5).frame(height: 64)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            }
            HStack(alignment: .top, spacing: 14) {
                Field(label: Bilingual("வகை", "Kind")) { Picker("", selection: $word.kind) { ForEach(WordKind.allCases) { Text($0.title.line).tag($0) } }.labelsHidden() }
                Field(label: Bilingual("பால்", "Gender")) { Picker("", selection: $word.gender) { ForEach(Gender.allCases) { Text($0.title.line).tag($0) } }.labelsHidden() }
                Field(label: Bilingual("துறைகள்", "Subjects")) { SubjectMenu(chosen: $word.subjects) }
            }
            if forAuthor {
                Field(label: Bilingual("வேறு தமிழ்ச் சொற்கள் (; கொண்டு பிரிக்கவும்)", "Other Tamil words, separated by ;")) { TextField("", text: $word.also) }
            }
            Divider()
            VStack(alignment: .leading, spacing: 3) {
                TwoLines(text: Bilingual("இந்தச் சொல் எங்கே பயன்படுகிறது?", "Where is this word used?"), size: 14)
                Text("இவை சொல்லைப் பற்றியவை, உங்களைப் பற்றியவை அல்ல. எதுவும் கட்டாயமில்லை. These describe the word, not you. All of them are optional.").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 14) {
                Field(label: Bilingual("நாடு", "Country")) { SuggestField(text: $word.country, type: "country", extra: ["India", "Sri Lanka", "Malaysia", "Singapore"]) }
                Field(label: Bilingual("மாவட்டம் / வட்டாரம்", "District or region")) { SuggestField(text: $word.region, type: "region", extra: ["Kongu", "Nellai", "Madurai", "Chennai", "Kanyakumari", "Thanjavur", "Jaffna"]) }
                Field(label: Bilingual("ஊர்", "Town or village")) { SuggestField(text: $word.locality, type: "locality") }
            }
            HStack(alignment: .top, spacing: 14) {
                Field(label: Bilingual("சமயம்", "Religion")) { SuggestField(text: $word.religion, type: "religion", extra: ["Hindu", "Christian", "Muslim", "Jain", "Buddhist"]) }
                Field(label: Bilingual("சமூகம் / சாதி", "Community or caste")) { SuggestField(text: $word.community, type: "community") }
            }
            Field(label: Bilingual("பயன்பாட்டுக் குறிப்பு", "Note about how it is used")) { TextField("", text: $word.note) }
            Toggle(isOn: $word.insulting) { TwoLines(text: Bilingual("இது ஒருவரை இழிவுபடுத்தும் சொல்", "This word insults people"), size: 12) }
            if word.insulting {
                if forAuthor {
                    Toggle(isOn: $word.showInsulting) { TwoLines(text: Bilingual("இருந்தாலும் பட்டியல்களில் காட்டு", "Show it in lists anyway"), size: 12) }
                } else {
                    Text("ஆசிரியர் முடிவு செய்யும் வரை இது மறைக்கப்படும். It stays hidden unless an author decides to show it.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
    }
}

struct SubjectMenu: View {
    @Binding var chosen: [String]
    @EnvironmentObject private var model: AppModel
    private static let groups: [(String, Bilingual)] = [("engineering", ExpertGroup.engineering.title), ("medicine", ExpertGroup.medicine.title), ("science", ExpertGroup.science.title), ("other", Bilingual("பிற", "Other"))]
    var body: some View {
        Menu {
            ForEach(Self.groups, id: \.0) { key, title in
                Menu(title.line) {
                    ForEach(model.library.subjects.filter { $0.group == key }) { s in
                        Toggle(s.title.line, isOn: Binding { chosen.contains(s.key) } set: { if $0 { chosen.append(s.key) } else { chosen.removeAll { $0 == s.key } } })
                    }
                }
            }
            if !chosen.isEmpty { Divider(); Button("அனைத்தையும் நீக்கு · Clear") { chosen = [] } }
        } label: {
            Text(chosen.isEmpty ? "எதுவுமில்லை · None" : chosen.compactMap { k in model.library.subjects.first { $0.key == k }?.title.english }.joined(separator: ", ")).lineLimit(1)
        }
    }
}

/// A text field with a menu of names already in use, so the same place is spelled one way.
struct SuggestField: View {
    @Binding var text: String
    let type: String
    var extra: [String] = []
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let used = (try? model.library.labels(type)) ?? []
        let names = used + extra.filter { !used.contains($0) }
        HStack(spacing: 2) {
            TextField("", text: $text)
            if !names.isEmpty {
                Menu { ForEach(names, id: \.self) { n in Button(n) { text = n } } } label: { Image(systemName: "chevron.down") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 20).accessibilityLabel("Choose a name already in use")
            }
        }
    }
}

/// Links a local word to its standard Tamil word.
struct StandardWordPicker: View {
    @Binding var word: Word
    @EnvironmentObject private var model: AppModel
    @State private var text = ""
    @State private var found: [Word] = []
    var body: some View {
        Field(label: Bilingual("இதன் பொதுத் தமிழ்ச் சொல்", "The standard Tamil word for it, if there is one")) {
            if word.standardKey.isEmpty {
                TextField("தேடு · Search", text: $text).textFieldStyle(.roundedBorder)
                ForEach(found) { w in
                    Button { word.standardKey = w.key; word.standardTamil = w.tamil; text = "" } label: {
                        HStack { Text(w.tamil).fontWeight(.semibold); Text(w.english).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    .buttonStyle(.link)
                }
            } else {
                HStack {
                    Chip(text: word.standardTamil, icon: "link", color: .peacock)
                    Button("மாற்று · Change") { word.standardKey = ""; word.standardTamil = "" }.buttonStyle(.link)
                }
            }
        }
        .onChange(of: text) { _, t in found = t.isEmpty ? [] : (try? model.library.search(WordFilter(text: t), limit: 5).words) ?? [] }
    }
}

struct AddWordPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var word = Word()
    @State private var saved: Word?
    var standard: Word?
    var onSave: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: Page.add.title, note: "உங்கள் ஊரில் பேசும் சொல்லைச் சேருங்கள். ஓர் ஆசிரியர் பிறகு அதைச் சரிபார்ப்பார். Add a word people use where you live. An author checks it afterwards. It stays on this Mac.")
                if model.profile == nil {
                    Panel(title: Bilingual("முதலில் உங்கள் பெயர்", "First, your name")) {
                        if !model.profiles.isEmpty { Button("உங்கள் பயனரைத் தேர்ந்தெடுங்கள் · Choose your profile") { model.page = .profiles } }
                        NewProfile(short: true)
                    }
                } else {
                    if let saved {
                        Notice(text: Bilingual("“\(saved.tamil)” சேர்க்கப்பட்டது. ஆசிரியருக்குக் காத்திருக்கிறது.", "Added “\(saved.tamil)”. It is waiting for an author. Open it to add a picture, sound or video."), icon: "checkmark.circle.fill", color: .green)
                        Button("சொல்லைத் திற · Open the word") { model.open(saved) }
                    }
                    Panel {
                        WordFields(word: $word)
                        StandardWordPicker(word: $word)
                    }
                    HStack {
                        Button { save() } label: { Label("சொல்லைச் சேமி · Save the word", systemImage: "checkmark") }.buttonStyle(.borderedProminent)
                        Button("அழி · Clear") { word = Word(); saved = nil }
                    }
                }
            }
            .padding(20).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }
        .onAppear {
            guard let standard, word.standardKey.isEmpty else { return }
            word.standardKey = standard.key; word.standardTamil = standard.tamil
            word.kind = standard.kind; word.english = standard.meanings.first ?? standard.english; word.subjects = standard.subjects; word.scientific = standard.scientific
        }
    }

    private func save() {
        guard let who = model.profile, let w = model.attempt({ try model.library.add(word, by: who) }) else { return }
        saved = w; word = Word()
        model.changed(); onSave?()
    }
}

struct AddWordSheet: View {
    let standard: Word
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        AddWordPage(standard: standard) { dismiss() }.frame(width: 780, height: 680)
            .safeAreaInset(edge: .bottom) { HStack { Spacer(); Button("மூடு · Close") { dismiss() }.keyboardShortcut(.cancelAction) }.padding(12).background(.bar) }
    }
}
