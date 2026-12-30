import AVKit
import SwiftUI
import TamilCore

extension Color {
    static let peacock = readable(light: (0.05, 0.42, 0.45), dark: (0.20, 0.62, 0.65))
    static let brick = readable(light: (0.70, 0.17, 0.13), dark: (0.95, 0.42, 0.36))

    /// A lighter version is used in dark mode, where the normal one is hard to see.
    private static func readable(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            let c = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

extension Bilingual {
    /// Both languages on one line, for buttons and menus.
    var line: String { "\(tamil) · \(english)" }
}

/// Tamil with English below it.
struct TwoLines: View {
    let text: Bilingual
    var size: CGFloat = 13
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(text.tamil).font(.system(size: size, weight: .medium))
            Text(text.english).font(.system(size: max(10, size - 2.5))).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PageHeader: View {
    let title: Bilingual
    var note: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TwoLines(text: title, size: 22)
            if let note { Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Chip: View {
    let text: String
    var icon: String?
    var color = Color.secondary
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).imageScale(.small) }
            Text(text)
        }
        .font(.system(size: 11, weight: .medium)).foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }
}

extension WordStatus {
    var color: Color {
        switch self {
        case .unreviewed: .secondary
        case .waiting, .assigned: .orange
        case .sentBack, .rejected: .brick
        case .approved: .blue
        case .certified: .green
        }
    }
    var icon: String {
        switch self {
        case .unreviewed: "circle.dashed"
        case .waiting, .assigned: "clock"
        case .sentBack: "arrow.uturn.left"
        case .rejected: "xmark"
        case .approved: "checkmark"
        case .certified: "checkmark.seal.fill"
        }
    }
}

/// Lays chips out in rows.
struct Flow: Layout {
    var spacing: CGFloat = 6
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (places: [CGPoint], size: CGSize) {
        var places: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.init(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            places.append(CGPoint(x: x, y: y))
            x += size.width + spacing; line = max(line, size.height); widest = max(widest, x - spacing)
        }
        return (places, CGSize(width: widest, height: y + line))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { rows(proposal.width ?? 400, subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, rows(bounds.width, subviews).places) {
            s.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .init(width: bounds.width, height: nil))
        }
    }
}

struct Notice: View {
    let text: Bilingual
    var icon = "exclamationmark.triangle"
    var color = Color.brick
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(text.tamil).font(.system(size: 12, weight: .medium))
                Text(text.english).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.25)))
    }

    static let notOfficial = Bilingual("இந்தச் சான்று அதிகாரப்பூர்வமானது அல்ல. பின்னர் மாறலாம்.", "Certification in this app is not official. That may change later.")
    static let notForSafety = Bilingual("கணினி மொழிபெயர்ப்பு தவறாக இருக்கலாம். மருத்துவ அல்லது பாதுகாப்பு முடிவுகளுக்குப் பயன்படுத்த வேண்டாம்.",
                                        "Computer translation can be wrong. Do not rely on it for medical or safety decisions.")
}

/// How many words a list has, with a button to show more of them.
struct ListFooter: View {
    let shown: Int, total: Int, things: Bilingual
    var note = ""
    @Binding var limit: Int
    var body: some View {
        HStack {
            Text("\(total.formatted()) \(things.line)" + (shown < total ? "  (முதல் \(shown.formatted()) · first \(shown.formatted()) shown)" : "") + note).foregroundStyle(.secondary)
            Spacer()
            if shown < total { Button("மேலும் காட்டு · Show more") { limit += 400 }.controlSize(.small) }
        }
        .font(.caption).padding(.horizontal, 12).padding(.vertical, 6)
    }
}

struct Empty: View {
    let text: Bilingual, icon: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary)
            VStack(spacing: 2) {
                Text(text.tamil).font(.system(size: 15, weight: .medium))
                Text(text.english).font(.callout).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
        }
        .padding(30).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A picture from Wikimedia Commons. Loads when it comes into view and is then kept on this Mac.
struct CommonsPicture: View {
    let file: String, width: Int, size: Commons.Size
    var fill = false
    @EnvironmentObject private var model: AppModel
    @State private var image: NSImage?
    @State private var failed = false
    @State private var slow = false

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else {
                Rectangle().fill(.quaternary.opacity(0.5)).frame(minHeight: 120)
                if failed {
                    VStack(spacing: 4) {
                        Image(systemName: "wifi.slash")
                        Text("படம் வரவில்லை · Picture not available").font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        if slow { Text("படம் வருகிறது · Waiting for Wikimedia").font(.caption2).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .task(id: file) {
            image = nil; failed = false; slow = false
            let folder = model.library.folder.appending(path: "Pictures")
            guard let url = Commons.address(for: file, width: width, size: size) else { failed = true; return }
            // The small copy from a list is shown until the larger one is here.
            if size == .large, let small = Commons.address(for: file, width: width, size: .small), let copy = Commons.local(small, in: folder) { image = NSImage(contentsOf: copy) }
            let patience = Task { try await Task.sleep(for: .seconds(4)); slow = true }
            defer { patience.cancel() }
            do {
                let copy = try await Commons.fetch(url, into: folder, first: size == .large)
                image = NSImage(contentsOf: copy) ?? image
                failed = image == nil
            } catch is CancellationError {} catch { failed = image == nil && !Task.isCancelled }
        }
    }
}

struct Video: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.controlsStyle = .inline
        v.player = AVPlayer(url: url)
        return v
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {
        if (view.player?.currentItem?.asset as? AVURLAsset)?.url != url { view.player = AVPlayer(url: url) }
    }
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player?.pause() }
}

/// A labelled field with both languages above it.
struct Field<Content: View>: View {
    let label: Bilingual
    var required = false
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(label.tamil).font(.system(size: 12, weight: .medium))
                Text(label.english).font(.system(size: 11)).foregroundStyle(.secondary)
                if required { Text("*").foregroundStyle(Color.brick).accessibilityLabel("required") }
            }
            content
        }
    }
}

struct Panel<Content: View>: View {
    var title: Bilingual?
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { TwoLines(text: title, size: 14) }
            content
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor).opacity(0.6)))
    }
}
