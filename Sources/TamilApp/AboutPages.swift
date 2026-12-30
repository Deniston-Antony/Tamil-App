import SwiftUI
import TamilCore
import UniformTypeIdentifiers

struct ProfilesPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var unlocking: Profile?
    @State private var pin = ""
    @State private var removing: Profile?
    @State private var signing: Profile?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: Page.profiles.title, note: "ஒரே மேக்கில் பலர் பயன்படுத்தலாம். உங்கள் சமயம், சாதி எதுவும் கேட்கப்படாது. Several people can share this Mac. The app never asks for your religion or caste.")
                if !model.profiles.isEmpty {
                    Panel(title: Bilingual("இந்த மேக்கில் உள்ளவர்கள்", "People on this Mac")) {
                        ForEach(model.profiles) { p in
                            row(p)
                            if p.id != model.profiles.last?.id { Divider() }
                        }
                    }
                }
                Panel(title: Bilingual("புதிய பயனர்", "New profile")) { NewProfile() }
                Panel(title: Bilingual("யார் என்ன செய்யலாம்", "Who can do what")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("**பங்களிப்பாளர் · Contributor:** adds words, pictures, sounds and videos.")
                        Text("**ஆசிரியர் · Author:** corrects and approves words, matches them to English and scientific names, and sends them to experts.")
                        Text("**வல்லுநர் · Expert:** an engineer, doctor or scientist who approves the words sent to their field, with a PIN and a signature.")
                    }
                    Notice(text: Bilingual("தகுதிகளை இந்தச் செயலி சரிபார்ப்பதில்லை. சான்றுகள் அதிகாரப்பூர்வமானவை அல்ல.", "The app does not check anyone's qualifications, and certificates are not official."))
                }
            }
            .padding(20).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }
        .alert("PIN", isPresented: Binding { unlocking != nil } set: { if !$0 { unlocking = nil; pin = "" } }, presenting: unlocking) { p in
            SecureField("PIN", text: $pin)
            Button("மாறு · Switch") { if model.attempt({ try model.library.isRight(pin: pin, for: p) }) == true { model.use(p) } else { model.problem = AppError.wrongPIN.localizedDescription } }
            Button("வேண்டாம் · Cancel", role: .cancel) {}
        } message: { Text("\($0.name)") }
        .confirmationDialog("பயனரை நீக்கவா? · Remove this profile?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, presenting: removing) { p in
            Button("நீக்கு · Remove \(p.name)", role: .destructive) { model.attempt { try model.library.removeProfile(p) }; model.reloadProfiles() }
        } message: { _ in Text("Their words, reviews and certificates stay.") }
        .sheet(item: $signing) { p in SignatureSheet(profile: p) }
    }

    private func row(_ p: Profile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: p.id == model.profile?.id ? "checkmark.circle.fill" : "person.crop.circle").font(.title2).foregroundStyle(p.id == model.profile?.id ? Color.peacock : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.system(size: 14, weight: .semibold))
                Text([p.role.title.line, p.group?.title.english, p.qualification.isEmpty ? nil : p.qualification].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let s = p.signature, let image = NSImage(data: s) { Image(nsImage: image).resizable().scaledToFit().frame(width: 90, height: 30).background(.white, in: RoundedRectangle(cornerRadius: 4)) }
            if p.role == .expert { Button("கையொப்பம் · Signature") { signing = p } }
            if p.id != model.profile?.id { Button("மாறு · Switch") { if p.hasPIN { unlocking = p } else { model.use(p) } } }
            Button { removing = p } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("நீக்கு · Remove").accessibilityLabel("Remove \(p.name)")
        }
    }
}

struct NewProfile: View {
    var short = false
    @EnvironmentObject private var model: AppModel
    @State private var name = ""
    @State private var role: Role = .contributor
    @State private var group: ExpertGroup = .engineering
    @State private var qualification = ""
    @State private var pin = ""
    @State private var again = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Field(label: Bilingual("பெயர்", "Name"), required: true) { TextField("", text: $name) }
                if !short { Field(label: Bilingual("பங்கு", "Role")) { Picker("", selection: $role) { ForEach(Role.allCases) { Text($0.title.line).tag($0) } }.labelsHidden() } }
            }
            if role == .expert {
                HStack(alignment: .top, spacing: 14) {
                    Field(label: Bilingual("துறை", "Field"), required: true) { Picker("", selection: $group) { ForEach(ExpertGroup.allCases) { Text($0.title.line).tag($0) } }.labelsHidden() }
                    Field(label: Bilingual("தகுதி", "Qualification, printed on certificates"), required: true) { TextField("e.g. B.E. Mechanical", text: $qualification) }
                }
            }
            if role != .contributor {
                HStack(alignment: .top, spacing: 14) {
                    Field(label: Bilingual("PIN", role == .expert ? "at least 6 letters or numbers" : "optional, at least 6 letters or numbers"), required: role == .expert) { SecureField("", text: $pin) }
                    Field(label: Bilingual("மீண்டும் PIN", "PIN again")) { SecureField("", text: $again) }
                }
                Text("PIN-ஐ மறந்தால் மீட்க முடியாது. A forgotten PIN cannot be recovered; you would make a new profile.").font(.caption).foregroundStyle(.secondary)
            }
            Button {
                if pin != again { model.problem = "இரண்டு PIN-களும் ஒன்றல்ல. The two PINs are different."; return }
                if let p = model.attempt({ try model.library.addProfile(name: name, role: role, group: role == .expert ? group : nil, qualification: role == .expert ? qualification : "", pin: role == .contributor ? "" : pin) }) {
                    model.reloadProfiles(select: p); name = ""; qualification = ""; pin = ""; again = ""
                }
            } label: { Label("பயனரை உருவாக்கு · Create profile", systemImage: "person.badge.plus") }
                .buttonStyle(.borderedProminent)
        }
        .textFieldStyle(.roundedBorder)
    }
}

/// An expert signs by dragging in the box, or chooses a picture of their signature.
struct SignatureSheet: View {
    let profile: Profile
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [[CGPoint]] = []
    @State private var choosing = false
    @State private var pin = ""
    @State private var problem = ""
    private let size = CGSize(width: 460, height: 150)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TwoLines(text: Bilingual("\(profile.name) கையொப்பம்", "Signature of \(profile.name)"), size: 17)
            Text("பெட்டிக்குள் இழுத்துக் கையொப்பமிடுங்கள். Drag inside the box to sign. It is printed on your certificates.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            drawing.frame(width: size.width, height: size.height).background(.white).clipShape(RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    if v.translation == .zero { lines.append([v.location]) } else if !lines.isEmpty { lines[lines.count - 1].append(v.location) }
                })
            HStack {
                SecureField("PIN", text: $pin).textFieldStyle(.roundedBorder).frame(width: 130)
                Text(problem.isEmpty ? "கையொப்பத்தை மாற்ற உங்கள் PIN தேவை. Your PIN is needed to change the signature." : problem)
                    .font(.caption).foregroundStyle(problem.isEmpty ? Color.secondary : .brick).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("அழி · Clear") { lines = [] }.disabled(lines.isEmpty)
                Button("படம் தேர்ந்தெடு · Choose a picture") { choosing = true }.disabled(pin.isEmpty)
                Spacer()
                Button("வேண்டாம் · Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("சேமி · Save") { let r = ImageRenderer(content: drawing.frame(width: size.width, height: size.height)); r.scale = 2; if let i = r.cgImage { save(Pictures.png(i)) } }
                    .buttonStyle(.borderedProminent).disabled(lines.isEmpty || pin.isEmpty)
            }
        }
        .padding(20).frame(width: 600)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image]) { r in
            guard case .success(let url) = r else { return }
            let ok = url.startAccessingSecurityScopedResource()
            if let picture = try? Pictures.shrink(url, side: 900) { save(picture) } else { problem = "அந்தப் படத்தைத் திறக்க முடியவில்லை. That picture cannot be read." }
            if ok { url.stopAccessingSecurityScopedResource() }
        }
    }

    private var drawing: some View {
        Canvas { c, _ in
            for line in lines { c.stroke(Path { $0.addLines(line.count == 1 ? [line[0], CGPoint(x: line[0].x + 1, y: line[0].y)] : line) }, with: .color(.black), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)) }
        }
    }

    private func save(_ image: Data?) {
        guard let image else { return }
        do { try model.library.setSignature(image, for: profile, pin: pin) } catch { problem = error.localizedDescription; pin = ""; return }
        model.reloadProfiles(); dismiss()
    }
}

struct CreditsPage: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: Page.credits.title, note: "தமிழ் செயலி · Tamil App, by Deniston Antony. Free and open source under the MIT licence.")
                Panel(title: Bilingual("முக்கிய அறிவிப்புகள்", "Important notices")) {
                    Notice(text: Notice.notOfficial)
                    Notice(text: Notice.notForSafety)
                    Notice(text: Bilingual("அகராதிச் சொற்கள் பொதுவெளி மூலங்களிலிருந்து வந்தவை; பிழைகள் இருக்கலாம். ஆசிரியர் சரிபார்க்கும் வரை “சரிபார்க்கப்படவில்லை” என்று காட்டப்படும்.",
                                           "Dictionary words come from public sources and may contain mistakes. They are marked “Not reviewed yet” until an author approves them."), icon: "book", color: .orange)
                    Notice(text: Bilingual("நீங்கள் சேர்க்கும் அனைத்தும் இந்த மேக்கிலேயே இருக்கும்.", "Everything you add stays on this Mac. The app goes online only for pictures, recordings and scientific name checks."), icon: "lock", color: .peacock)
                }
                list(Bilingual("சொற்கள்", "Words"), Source.words.filter { $0.key != "you" })
                list(Bilingual("படங்களும் ஒலிகளும்", "Pictures and sounds"), Source.media)
                list(Bilingual("மொழிபெயர்ப்பும் கருவிகளும்", "Translation and tools"), Source.tools)
                Button { NSWorkspace.shared.open(model.library.folder) } label: { Label("உங்கள் கோப்புகளைக் காட்டு · Show your files", systemImage: "folder") }
            }
            .padding(20).frame(maxWidth: 860).frame(maxWidth: .infinity)
        }
    }

    private func list(_ title: Bilingual, _ sources: [Source]) -> some View {
        Panel(title: title) {
            ForEach(sources) { s in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        if let u = URL(string: s.home), !s.home.isEmpty { Link(s.name, destination: u) } else { Text(s.name) }
                        Spacer()
                        if let u = URL(string: s.licenceURL), !s.licenceURL.isEmpty { Link(s.licence, destination: u).font(.caption) } else { Text(s.licence).font(.caption).foregroundStyle(.secondary) }
                    }
                    .font(.system(size: 13, weight: .medium))
                    Text(s.use.line).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if s.id != sources.last?.id { Divider() }
            }
        }
    }
}
