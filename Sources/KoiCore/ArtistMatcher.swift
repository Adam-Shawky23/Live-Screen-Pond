import Foundation

public enum ArtistMatcher {
    private static let latin = try! NSRegularExpression(pattern: "\\bham+[ou] ?[eai]l ?m[aeiou]?rsh[aeiou]?d(y|i|ee|ey)\\b")
    private static let arabic = "حمو المرشدي"

    private static let danceTitle = normalize("انا 5 استار على كوكبى")

    /// The one song for the party. To use another, change the title above.
    static func isDanceSong(title: String, artist: String) -> Bool {
        normalize(title).contains(danceTitle) && isHamo(title: title, artist: artist)
    }

    /// The slow show has one song too.
    static func isSlowSong(title: String, artist: String) -> Bool {
        normalize(title).hasPrefix("love me not") && (normalize(artist) + " " + normalize(title)).contains("ravyn lenae")
    }

    /// Which dance a song gets, if any.
    public static func show(title: String, artist: String) -> Pond.Show? {
        isDanceSong(title: title, artist: artist) ? .party : isSlowSong(title: title, artist: artist) ? .cinema : nil
    }

    static func isHamo(title: String, artist: String) -> Bool {
        let s = normalize(artist) + " | " + normalize(title)
        return s.contains(arabic) || latin.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Lowercase, no accents or Arabic vowel marks, one spelling per Arabic letter, punctuation as spaces.
    static func normalize(_ s: String) -> String {
        let swaps: [Character: Character] = ["أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ى": "ي", "ی": "ي", "ئ": "ي", "ة": "ه", "ؤ": "و", "٥": "5"]
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
        let bare = folded.unicodeScalars.filter { !(0x064B...0x065F).contains($0.value) && $0.value != 0x0640 && $0.value != 0x0670 }
        let mapped = String(String.UnicodeScalarView(bare)).map { c -> Character in
            swaps[c] ?? (c.isLetter || c.isNumber ? c : " ")
        }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }
}
