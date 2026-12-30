import SwiftUI
import TamilCore

@main
enum Start {
    @MainActor static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 {
            Snapshot.run(into: URL(filePath: CommandLine.arguments[i + 1]))
        } else {
            TamilApp.main()
        }
    }

    /// Files packed inside the app, or in the project folder while developing.
    static func resource(_ name: String, developing path: String) -> URL {
        if let url = Bundle.main.resourceURL?.appending(path: name), FileManager.default.fileExists(atPath: url.path) { return url }
        return URL(filePath: FileManager.default.currentDirectoryPath).appending(path: path)
    }
    static var dictionary: URL {
        ProcessInfo.processInfo.environment["TAMIL_DICTIONARY"].map { URL(filePath: $0) } ?? resource("dictionary.sqlite", developing: "build/dictionary.sqlite")
    }
    static var helper: URL { resource("helper.py", developing: "Tools/helper.py") }
}

struct TamilApp: App {
    @StateObject private var start = Startup()
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate

    var body: some Scene {
        Window("தமிழ் செயலி · Tamil App", id: "main") {
            Group {
                if let model = start.model { RootView().environmentObject(model) } else {
                    Empty(text: Bilingual("செயலியைத் தொடங்க முடியவில்லை", start.problem), icon: "exclamationmark.triangle")
                }
            }
            .frame(minWidth: 1000, minHeight: 640)
            .tint(.peacock)
        }
        .defaultSize(width: 1320, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("சொல் சேர் · Add a Word") { start.model?.page = .add }.keyboardShortcut("n")
                Button("மொழிபெயர்ப்பு · Translate") { start.model?.page = .translate }.keyboardShortcut("t")
            }
            CommandGroup(replacing: .help) { Button("நன்றியும் அறிவிப்பும் · Credits and Notices") { start.model?.page = .credits } }
        }
    }

    @MainActor final class Startup: ObservableObject {
        let model: AppModel?, problem: String
        init() {
            do {
                model = try AppModel(dictionary: Start.dictionary, folder: AppModel.folder, helper: Start.helper); problem = ""
                Delegate.translator = model?.translator
            } catch { model = nil; problem = error.localizedDescription }
        }
    }

    final class Delegate: NSObject, NSApplicationDelegate {
        nonisolated(unsafe) static var translator: Translator?
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            Task { await Delegate.translator?.stop(); NSApp.reply(toApplicationShouldTerminate: true) }
            return .terminateLater
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.page) {
                ForEach(Page.sections, id: \.0) { title, pages in
                    Section(title.line) {
                        ForEach(pages) { p in
                            PageLabel(page: p).badge(model.waiting(on: p)).tag(p)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 225, max: 280)
            .safeAreaInset(edge: .bottom) {
                Button { model.page = .profiles } label: {
                    HStack {
                        Image(systemName: "person.crop.circle.fill").font(.title2).foregroundStyle(Color.peacock)
                        if let p = model.profile { TwoLines(text: Bilingual(p.name, p.role.title.line)) } else {
                            TwoLines(text: model.profiles.isEmpty ? Bilingual("பயனரை உருவாக்கு", "Create a profile") : Bilingual("பயனரைத் தேர்ந்தெடு", "Choose a profile"))
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(12).background(.bar)
            }
        } detail: {
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .alert("கவனிக்கவும் · Please note", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }) { Button("சரி · OK") {} } message: { Text(model.problem ?? "") }
    }

    private struct PageLabel: View {
        let page: Page
        @Environment(\.backgroundProminence) private var prominence
        var body: some View {
            Label { TwoLines(text: page.title, size: 12).padding(.vertical, -1) } icon: {
                Image(systemName: page.icon).foregroundStyle(prominence == .increased ? Color.white : .peacock)
            }
        }
    }

    @ViewBuilder private var detail: some View {
        switch model.page ?? .lookUp {
        case .verbs: VerbsPage()
        case .pictures: PicturesPage()
        case .translate: TranslatePage(sample: Snapshot.sample)
        case .add: AddWordPage()
        case .author: AuthorPage()
        case .expert: ExpertPage()
        case .certificates: CertificatesPage()
        case .profiles: ProfilesPage()
        case .credits: CreditsPage()
        case let page: WordListPage(page: page).id(page)
        }
    }
}
