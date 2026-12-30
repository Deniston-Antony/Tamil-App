import Foundation

/// Small helpers for Tamil and English text.
public enum TamilText {
    /// Invisible characters that scanning and web pages leave behind.
    private static let invisible: Set<UInt32> = [0x00AD, 0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x2060, 0xFEFF]

    /// Removes invisible characters and uses one spelling for each letter.
    ///
    /// This works on Unicode scalars on purpose. Swift joins an invisible character to the Tamil letter
    /// before it, so `replacing("\u{200C}", with: "")` silently does nothing.
    public static func clean(_ text: String) -> String {
        let kept = text.unicodeScalars.filter { !invisible.contains($0.value) }
        return String(String.UnicodeScalarView(kept)).precomposedStringWithCanonicalMapping
    }

    /// Cleans the text and turns every run of spaces and line breaks into one space.
    public static func tidy(_ text: String) -> String {
        clean(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func hasTamil(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0B80...0x0BFF).contains($0.value) }
    }

    public static func hasLatin(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x41...0x5A).contains($0.value) || (0x61...0x7A).contains($0.value) }
    }

    /// Words in reading order, without punctuation. Vowel signs stay attached to their letters.
    public static func words(in text: String) -> [String] {
        clean(text).split { ch in
            !ch.unicodeScalars.contains { s in
                (0x0B80...0x0BFF).contains(s.value) || CharacterSet.alphanumerics.contains(s) || s == "'" || s == "-"
            }
        }
        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'-")) }
        .filter { !$0.isEmpty }
    }

    /// Short search keys of a meaning: "to come, arrive (somewhere)" gives come and arrive.
    /// The same rule as keys_of() in Tools/build_database.py.
    public static func keys(_ meaning: String) -> [String] {
        meaning.replacing(#/\([^)]*\)/#, with: "").lowercased().split(whereSeparator: { ";,:".contains($0) }).map { part in
            part.trimmingCharacters(in: CharacterSet(charactersIn: " .")).replacing(#/^(to|a|an|the)\s+/#, with: "")
        }.filter { !$0.isEmpty }
    }

    /// Text read from a picture has a line break at the end of every printed line. This joins lines that belong to one sentence:
    /// a line that is nearly as long as the longest one and does not end a sentence runs on into the next.
    public static func joinLines(_ text: String) -> String {
        clean(text).components(separatedBy: "\n\n").map { paragraph -> String in
            let lines = paragraph.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let longest = lines.map(\.count).max() ?? 0
            return zip(lines, lines.dropFirst()).reduce(lines.first ?? "") { text, pair in
                let runsOn = pair.0.count * 10 >= longest * 7 && !".!?:;।".contains(pair.0.last!)
                return text + (runsOn ? " " : "\n") + pair.1
            }
        }
        .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// True when the text is one word, such as something to look up instead of translate.
    public static func isSingleWord(_ text: String) -> Bool { words(in: text).count == 1 }
}
