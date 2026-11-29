import Foundation
import Combine

/// The last things voice heard, for checking what it misses (Settings → Voice log). Kept in memory
/// only, so nothing said at practice is saved.
@MainActor
final class VoiceLog: ObservableObject {
    static let shared = VoiceLog()
    static let limit = 50

    struct Entry: Identifiable, Equatable {
        let id = UUID()
        let date: Date
        /// The recognizer's best guess
        let heard: String
        /// The guess that was acted on (may be one of the other guesses); nil when it was ignored
        let understoodAs: String?
    }

    /// Newest first
    @Published private(set) var entries: [Entry] = []

    func add(heard: String, understoodAs: String?, at date: Date = Date()) {
        entries.insert(Entry(date: date, heard: heard, understoodAs: understoodAs), at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    func clear() { entries = [] }
}
