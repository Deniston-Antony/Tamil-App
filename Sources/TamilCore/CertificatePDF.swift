import AppKit

/// Draws the review certificate as an A4 PDF. Every page says that it is not official.
enum CertificatePDF {
    static let page = CGRect(x: 0, y: 0, width: 595, height: 842), margin: CGFloat = 48
    static let notice = Bilingual("இது அதிகாரப்பூர்வமான சான்றிதழ் அல்ல", "NOT AN OFFICIAL CERTIFICATION")
    static let explanation = Bilingual("தமிழ் செயலி உருவாக்கிய மதிப்பாய்வுப் பதிவு. இதற்குச் சட்ட அல்லது தொழில்முறை மதிப்பு இல்லை.",
                                       "A review record made with Tamil App. It has no legal or professional standing.")

    private static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size, weight: weight) }

    private static func text(_ s: String, _ font: NSFont, _ color: NSColor = .black, center: Bool = false) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = center ? .center : .natural
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }

    private static func height(_ s: NSAttributedString, _ width: CGFloat) -> CGFloat {
        ceil(s.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
    }

    static func data(_ c: Certificate, words: [Word], signature: Data?) throws -> Data {
        let out = NSMutableData()
        var box = page
        guard let consumer = CGDataConsumer(data: out),
              let pdf = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle: "Tamil App review \(c.number)", kCGPDFContextCreator: "Tamil App"] as CFDictionary)
        else { throw AppError.problem("Could not create the certificate.") }
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: true)
        defer { NSGraphicsContext.current = previous }

        let ink = NSColor(srgbRed: 0.10, green: 0.16, blue: 0.24, alpha: 1), soft = NSColor(white: 0.38, alpha: 1), red = NSColor(srgbRed: 0.72, green: 0.11, blue: 0.11, alpha: 1)
        let width = page.width - margin * 2, columns: [CGFloat] = [0.40, 0.34, 0.26].map { $0 * width }
        var y: CGFloat = 0, number = 0

        func draw(_ s: NSAttributedString, x: CGFloat = margin, width w: CGFloat? = nil, gap: CGFloat = 0) {
            let w = w ?? width, h = height(s, w)
            s.draw(with: CGRect(x: x, y: y, width: w, height: h), options: [.usesLineFragmentOrigin, .usesFontLeading])
            y += h + gap
        }
        func rule(_ color: NSColor, _ thickness: CGFloat = 0.6) {
            color.setFill(); CGRect(x: margin, y: y, width: width, height: thickness).fill(); y += thickness
        }
        func begin() {
            pdf.beginPDFPage(nil)
            pdf.translateBy(x: 0, y: page.height); pdf.scaleBy(x: 1, y: -1)
            number += 1
            ink.setStroke()
            let frame = NSBezierPath(rect: page.insetBy(dx: 24, dy: 24)); frame.lineWidth = 1.2; frame.stroke()
            y = page.height - 62
            draw(text("\(notice.tamil)  ·  \(notice.english)", font(8.5, .semibold), red, center: true), gap: 1)
            draw(text("\(c.number)  ·  பக்கம் \(number)  ·  Page \(number)", font(8.5), soft, center: true))
            y = margin
        }
        func header() {
            y += 6
            for (i, title) in [Bilingual("தமிழ்ச் சொல்", "Tamil word"), Bilingual("ஆங்கிலம்", "English"), Bilingual("அறிவியல் பெயர் / துறை", "Scientific name or subject")].enumerated() {
                let x = margin + columns[..<i].reduce(0, +), top = y
                draw(text(title.tamil, font(9.5, .semibold), ink), x: x, width: columns[i] - 10); draw(text(title.english, font(8), soft), x: x, width: columns[i] - 10)
                if i < 2 { y = top }
            }
            y += 4; rule(ink, 0.9); y += 5
        }

        begin()
        draw(text("சொல் மதிப்பாய்வுச் சான்று", font(25, .bold), ink, center: true), gap: 2)
        draw(text("Word Review Certificate", font(15), soft, center: true), gap: 14)

        let lines = [text(notice.tamil, font(13, .bold), red, center: true), text(notice.english, font(12, .bold), red, center: true),
                     text(explanation.tamil, font(9), red, center: true), text(explanation.english, font(9), red, center: true)]
        let boxHeight = lines.reduce(20) { $0 + height($1, width - 24) }
        let frame = NSBezierPath(roundedRect: CGRect(x: margin, y: y, width: width, height: boxHeight), xRadius: 6, yRadius: 6)
        red.withAlphaComponent(0.06).setFill(); frame.fill(); red.setStroke(); frame.lineWidth = 1; frame.stroke()
        y += 10
        lines.forEach { draw($0, x: margin + 12, width: width - 24) }
        y += 24

        let date = c.at.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "en_GB")))
        for (label, value) in [(Bilingual("சான்று எண்", "Number"), c.number), (Bilingual("மதிப்பாய்வாளர்", "Reviewer"), c.expert), (Bilingual("தகுதி (அவரே கூறியது)", "Qualification, as stated by the reviewer"), c.qualification),
                               (Bilingual("துறை", "Field"), "\(c.group.title.tamil)  ·  \(c.group.title.english)"), (Bilingual("நாள்", "Date"), date), (Bilingual("சொற்கள்", "Words"), String(words.count))] {
            let top = y
            draw(text(label.tamil, font(10, .medium), ink), width: 190); draw(text(label.english, font(8), soft), width: 190)
            let bottom = y
            y = top + 2
            draw(text(value, font(12, .medium)), x: margin + 200, width: width - 200)
            y = max(y, bottom) + 6
        }
        y += 4
        header()
        for w in words {
            let subject = w.scientific.isEmpty ? w.subjects.joined(separator: ", ") : w.scientific
            let italic = NSFontManager.shared.convert(font(10), toHaveTrait: .italicFontMask)
            let cells = [text(w.allTamil.prefix(3).joined(separator: "; "), font(11.5, .medium)), text(w.english, font(10)), text(subject, w.scientific.isEmpty ? font(10) : italic)]
            let h = zip(cells, columns).map { height($0, $1 - 10) }.max() ?? 0
            if y + h > page.height - 100 { pdf.endPDFPage(); begin(); header() }
            let top = y
            for (i, cell) in cells.enumerated() { y = top; draw(cell, x: margin + columns[..<i].reduce(0, +), width: columns[i] - 10) }
            y = top + h + 5
            rule(NSColor(white: 0.82, alpha: 1), 0.5); y += 5
        }

        if y + 150 > page.height - 80 { pdf.endPDFPage(); begin() }
        y += 22
        let top = y
        if let image = signature.flatMap(NSImage.init(data:)), image.size.width > 0, image.size.height > 0 {
            let scale = min(180 / image.size.width, 54 / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: margin, y: top + 54 - size.height, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        y = top + 58
        ink.setFill(); CGRect(x: margin, y: y, width: 200, height: 0.8).fill()
        y += 5
        draw(text(c.expert, font(11, .semibold)), width: 220)
        draw(text("மதிப்பாய்வாளர் கையொப்பம்  ·  Reviewer's signature", font(8), soft), width: 220)
        y = top + 40
        draw(text("சரிபார்ப்புக் குறியீடு  ·  Check code", font(8), soft), x: margin + width - 200, width: 200, gap: 2)
        draw(text(c.code, .monospacedSystemFont(ofSize: 12, weight: .medium)), x: margin + width - 200, width: 200, gap: 2)
        draw(text("The app checks the digital signature of each word against this record.", font(8), soft), x: margin + width - 200, width: 200)
        pdf.endPDFPage()
        pdf.closePDF()
        return out as Data
    }
}
