import PDFKit
import SwiftUI
import TamilCore

/// `TamilApp --snapshot <folder>` saves a picture of every page, using made-up people and an off-screen window.
/// It is how the pictures in the README are made, and a quick way to check the layout. It never touches your own words.
@MainActor
enum Snapshot {
    static var sample: String?

    static func run(into folder: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let only = Set(CommandLine.arguments.last.map { $0.contains("/") ? "" : $0 }?.split(separator: ",").map(String.init) ?? [])
        Task { @MainActor in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let temporary = FileManager.default.temporaryDirectory.appending(path: "TamilAppSnapshot-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: temporary) }
                let model = try AppModel(dictionary: Start.dictionary, folder: temporary, helper: Start.helper)
                let people = try prepare(model)
                for page in Page.allCases where only.isEmpty || only.contains(page.rawValue) {
                    try await take(page, model, people, folder)
                }
                await model.translator.stop()
                exit(0)
            } catch { print("snapshot failed:", error.localizedDescription); exit(1) }
        }
        app.run()
    }

    private static func prepare(_ model: AppModel) throws -> (author: Profile, expert: Profile) {
        let l = model.library
        let writer = try l.addProfile(name: "Meena", role: .contributor)
        let author = try l.addProfile(name: "Kannan", role: .author)
        let expert = try l.addProfile(name: "Priya", role: .expert, group: .engineering, qualification: "B.E. Mechanical", pin: "2468")
        func word(_ tamil: String, _ english: String, _ change: (inout Word) -> Void) throws -> Word {
            var w = Word(); w.tamil = tamil; w.english = english; w.kind = .thing; change(&w)
            return try l.add(w, by: writer)
        }
        if let nut = try l.lookUp("groundnut").first(where: { !$0.tamil.contains(" ") }) {
            _ = try word("மல்லாட்டை", "groundnut, peanut") { $0.kind = .plant; $0.region = "Villupuram"; $0.country = "India"; $0.standardKey = nut.key; $0.standardTamil = nut.tamil }
        }
        _ = try word("கடலக்கா", "groundnut, peanut") { $0.kind = .plant; $0.region = "Kongu"; $0.country = "India" }
        for (tamil, english) in [("உருளைத் தாங்கி", "roller bearing"), ("விசையாழி", "turbine"), ("பற்சக்கரம்", "gear wheel"), ("அழுத்தமானி", "pressure gauge")] {
            let w = try word(tamil, english) { $0.kind = .term; $0.subjects = ["mechanical"]; $0.explanation = english == "turbine" ? "நீர், நீராவி அல்லது காற்றின் விசையால் சுழலும் பொறி." : "" }
            try l.assign(l.approve(w, by: author), to: .engineering, by: author)
        }
        let queue = try l.expertQueue(.engineering)
        try l.certify(Array(queue.prefix(2)), by: expert, pin: "2468")
        model.reloadProfiles(select: author)
        return (author, expert)
    }

    private static func take(_ page: Page, _ model: AppModel, _ people: (author: Profile, expert: Profile), _ folder: URL) async throws {
        let l = model.library
        func pick(_ text: String, _ kind: WordKind? = nil) throws -> String? { try l.search(WordFilter(text: text, kinds: kind.map { [$0] } ?? [])).words.first?.key }
        model.use(page == .expert ? people.expert : people.author)
        switch page {
        case .lookUp: model.filters[page] = WordFilter(text: "வந்தான்"); model.selection[page] = try pick("வந்தான்")
        case .verbs: model.selection[page] = try pick("எழுது", .verb)
        case .animals, .pictures: model.selection[page] = try pick("யானை", .animal) ?? pick("யானை")
        case .places: model.selection[page] = try pick("பாலம்", .place)
        case .things: model.selection[page] = try pick("நாற்காலி", .thing)
        case .engineering: var f = page.filter!; f.text = "turbine"; model.filters[page] = f; model.selection[page] = try l.search(f).words.first { !$0.explanation.isEmpty }?.key
        case .medicine: var f = page.filter!; f.text = "catheter"; model.filters[page] = f; model.selection[page] = try l.search(f).words.first { !$0.explanation.isEmpty }?.key
        case .people: var f = page.filter!; f.gender = .female; model.filters[page] = f; model.selection[page] = try pick("ஆசிரியை", .person)
        case .author: model.selection[page] = try l.authorQueue().first?.key
        case .expert: model.selection[page] = try l.expertQueue(.engineering).first?.key
        case .certificates: model.selection[page] = try l.certificates().first?.number
        case .translate: sample = "The turbine bearing is damaged. Switch off the pump and check the oil pressure before you restart the engine."
        default: break
        }
        model.page = page
        for (name, look) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: look)  // for the whole app, or menus keep the look of the Mac
            let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 1320, height: 840), styleMask: [.borderless], backing: .buffered, defer: false)
            let view = NSHostingView(rootView: RootView().environmentObject(model).tint(.peacock).environment(\.controlActiveState, .key).frame(width: 1320, height: 840).background(Color(nsColor: .windowBackgroundColor)))
            window.contentView = view
            window.orderFrontRegardless()
            try await Task.sleep(for: .seconds(page == .translate ? 5 : page == .pictures ? 6 : page.filter != nil ? 2.2 : 1.4))
            for _ in 0..<90 where await Commons.isBusy { try await Task.sleep(for: .seconds(1)) }  // Wikimedia can take a while
            view.layoutSubtreeIfNeeded()
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                paintCertificate(view, in: view, on: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: page.rawValue + name + ".png"))
            }
            window.orderOut(nil)
            if !CommandLine.arguments.contains("--dark") { break }
        }
    }

    /// The certificate preview does not draw itself into a picture, so this draws the same page.
    private static func paintCertificate(_ view: NSView, in root: NSView, on rep: NSBitmapImageRep) {
        for v in view.subviews where !v.isHidden {
            let frame = v.convert(v.bounds, to: root)
            if let preview = v as? PDFView, let page = preview.document?.page(at: 0) {
                draw(on: rep, root) { place in
                    let box = page.bounds(for: .mediaBox), scale = min(frame.width / box.width, frame.height / box.height) * 0.96
                    let target = place(CGRect(x: frame.midX - box.width * scale / 2, y: frame.midY - box.height * scale / 2, width: box.width * scale, height: box.height * scale))
                    NSColor(white: 0.86, alpha: 1).setFill(); place(frame).fill()
                    NSColor.white.setFill(); target.fill()
                    guard let c = NSGraphicsContext.current?.cgContext else { return }
                    c.saveGState(); c.translateBy(x: target.minX, y: target.minY); c.scaleBy(x: scale, y: scale); page.draw(with: .mediaBox, to: c); c.restoreGState()
                }
            } else { paintCertificate(v, in: root, on: rep) }
        }
    }

    private static func draw(on rep: NSBitmapImageRep, _ root: NSView, _ work: ((CGRect) -> CGRect) -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        root.effectiveAppearance.performAsCurrentDrawingAppearance {
            work { r in root.isFlipped ? CGRect(x: r.minX, y: root.bounds.height - r.maxY, width: r.width, height: r.height) : r }
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
