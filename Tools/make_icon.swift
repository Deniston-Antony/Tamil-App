// Draws the app icon, the first Tamil letter "அ":  swift Tools/make_icon.swift Resources/AppIcon.icns
import AppKit

let folder = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }

for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let pixels = points * scale, unit = CGFloat(pixels) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let tile = NSBezierPath(roundedRect: CGRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit), xRadius: 186 * unit, yRadius: 186 * unit)
    NSGradient(starting: NSColor(srgbRed: 0.03, green: 0.33, blue: 0.37, alpha: 1), ending: NSColor(srgbRed: 0.08, green: 0.52, blue: 0.54, alpha: 1))!.draw(in: tile, angle: 90)
    let letter = NSAttributedString(string: "அ", attributes: [.font: NSFont.systemFont(ofSize: 540 * unit, weight: .bold), .foregroundColor: NSColor.white])
    // Centre the drawn shape itself; the font's own line height sits too high.
    let shape = CTLineGetImageBounds(CTLineCreateWithAttributedString(letter), NSGraphicsContext.current!.cgContext)
    let context = NSGraphicsContext.current!.cgContext
    context.textPosition = CGPoint(x: 512 * unit - shape.midX, y: 512 * unit - shape.midY)
    CTLineDraw(CTLineCreateWithAttributedString(letter), context)
    try rep.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}

let pack = Process()
pack.executableURL = URL(filePath: "/usr/bin/iconutil")
pack.arguments = ["--convert", "icns", "--output", CommandLine.arguments[1], folder.path]
try pack.run()
pack.waitUntilExit()
exit(pack.terminationStatus)
