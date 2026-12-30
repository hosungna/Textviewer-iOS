import Foundation
import CryptoKit

/// A bookmark saved at a character offset in the cleaned book text.
struct BookmarkEntry: Codable, Identifiable, Hashable {
    var offset: Int
    var label: String

    var id: Int { offset }
}

/// One book on the Recent shelf, with its saved reading position and settings.
struct BookRecord: Codable, Identifiable {
    var uri: String
    var title: String
    var position: Int
    var progress: Double
    var codePage: Int
    var joinMode: Int
    var lastRead: Double
    var bookmarks: [BookmarkEntry]

    var id: String { uri }
}

/// Settings and reading positions (port of the Android ReaderState), persisted as JSON
/// in UserDefaults.
struct ReaderState: Codable {
    var theme: String = "Paper"
    var font: String = "Serif"
    var fontSize: Double = 18
    var spacing: Double = 1.55
    var twoPages: Bool = true
    var animate: Bool = true
    var language: String = "system"
    var books: [BookRecord] = []
}

/// Loads and saves ReaderState in UserDefaults and keeps cached copies of opened books.
enum ReaderStore {
    private static let prefsKey = "textviewer_state_json"
    private static let badKey = "textviewer_state_json_bad"

    static func load() -> ReaderState {
        let defaults = UserDefaults.standard
        guard let raw = defaults.string(forKey: prefsKey), let data = raw.data(using: .utf8) else {
            return ReaderState()
        }
        do {
            var s = try JSONDecoder().decode(ReaderState.self, from: data)
            if !["Paper", "Sepia", "Green", "Night"].contains(s.theme) { s.theme = "Paper" }
            if !["Serif", "Sans", "Monospace"].contains(s.font) { s.font = "Serif" }
            if !["system", "en", "ko"].contains(s.language) { s.language = "system" }
            s.fontSize = min(max(s.fontSize.isNaN ? 18 : s.fontSize, 10), 40)
            s.spacing = min(max(s.spacing.isNaN ? 1.55 : s.spacing, 1.1), 2.5)
            for i in s.books.indices {
                s.books[i].position = max(0, s.books[i].position)
                s.books[i].joinMode = min(max(s.books[i].joinMode, 0), 2)
                s.books[i].progress = min(max(s.books[i].progress.isNaN ? 0 : s.books[i].progress, 0), 1)
                s.books[i].bookmarks.sort { $0.offset < $1.offset }
            }
            return s
        } catch {
            // Unreadable settings: keep a copy rather than silently overwriting them.
            defaults.set(raw, forKey: badKey)
            return ReaderState()
        }
    }

    static func save(_ state: ReaderState) {
        if let data = try? JSONEncoder().encode(state), let raw = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(raw, forKey: prefsKey)
        }
    }

    static func sha1(_ text: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func booksDirectory() -> URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("books", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// Cached copy of a picked book, so it always reopens even if the picked file moves.
    static func cacheURL(for uri: String) -> URL {
        return booksDirectory().appendingPathComponent(sha1(uri) + ".txt")
    }
}
