import Foundation

// MARK: - What the coach says
//
// Who's fielding: a scorebook number ("6"), a position word ("short") or a player's name ("Jake").
// It sticks until another one is said. The only result to call is "safe" (or "error"): a rep with no
// call is an out ("out" also works, for coaches who say it). "Undo" takes back the last rep, and
// "skip" ("bad hop", "bad fungo", "no rep", "do over") throws the rep out so it isn't recorded.
// "Ghost Runner pause" / "Ghost Runner resume". A drill name ("tag up", "home to first") switches drills,
// and "routine", "pressure" or "hair on fire" switches the intensity.
// In Home to 1st the coach can also call the play: "straight up", "on the run", "backhand" ("make it a
// backhand"), or a double play ("turn two", "roll it", "let's get two", "double play"); where it's
// fielded sets the route (5 → 5-4-3, 6 → 6-4-3, 4 → 4-6-3, 3 → 3-6-3). The play sticks, even when
// the fielder changes. A call is only those words; anything with other words in it is talk and is ignored.

struct VoiceCommand: Equatable {
    enum Action: Equatable {
        case safe
        /// Optional: a rep with no call is an out anyway; this logs it right away
        case out
        /// Not an out, like safe, but counted as an error
        case error
        case undo
        /// Throw the rep out (bad fungo, terrible hop): it isn't recorded at all
        case skip
        case pause
        case resume
    }

    /// Who the coach named, if anyone
    let fielder: Fielder?
    let action: Action?
    /// The play called, if any ("backhand", "turn two")
    var playType: PlayType? = nil
    /// A drill to switch to, by its name in the drill list ("Tag up")
    var drill: String? = nil
    /// "Routine", "pressure", "hair on fire"
    var intensity: Intensity? = nil
    /// Said (at least partly) before the bat strike that started the current rep: a fielder or play
    /// in it is for the new rep, a "safe" or "error" for the one before
    var beforeStrike = false
}

enum VoiceCommandParser {
    /// "Okay, here we go, let's make it a backhand at short"; anything longer is conversation
    static let maxWords = 12

    struct RosterName: Equatable {
        let id: UUID
        let name: String
    }

    static func parse(_ text: String, roster: [RosterName] = []) -> VoiceCommand? {
        var words = normalize(text)
        guard !words.isEmpty, words.count <= maxWords else { return nil }

        // Drill names first: "home to second" isn't the second baseman, "get 'em at home" keeps its "at"
        var drill: String?
        drillSearch: for (name, phrases) in drillPhrases {
            for phrase in phrases {
                if let i = index(of: phrase, in: words) {
                    drill = name
                    words.removeSubrange(i..<(i + phrase.count))
                    break drillSearch
                }
            }
        }
        var intensity: Intensity?
        intensitySearch: for (level, phrases) in intensityPhrases {
            for phrase in phrases {
                if let i = index(of: phrase, in: words) {
                    intensity = level
                    words.removeSubrange(i..<(i + phrase.count))
                    break intensitySearch
                }
            }
        }
        var playType: PlayType?
        search: for (type, phrases) in playPhrases {
            for phrase in phrases {
                if let i = index(of: phrase, in: words) {
                    playType = type
                    words.removeSubrange(i..<(i + phrase.count))
                    break search
                }
            }
        }
        // Filler coaches say around a call: "okay, here we go, straight up third", "backhand at short"
        for filler in fillers {
            while let i = index(of: filler, in: words) { words.removeSubrange(i..<(i + filler.count)) }
        }

        if drill == nil, playType == nil, intensity == nil {
            if words == ["undo"] || words == ["scratch", "that"] {
                return VoiceCommand(fielder: nil, action: .undo)
            }
            if skipPhrases.contains(words) {
                return VoiceCommand(fielder: nil, action: .skip)
            }
            if words.count == 3, Array(words[0...1]) == ["ghost", "runner"] {
                if pauseWords.contains(words[2]) { return VoiceCommand(fielder: nil, action: .pause) }
                if resumeWords.contains(words[2]) { return VoiceCommand(fielder: nil, action: .resume) }
                return nil
            }
        }
        // "Safe", "out" or "error", whichever is said last
        var action: VoiceCommand.Action?
        if let i = words.lastIndex(where: { ["safe", "out", "error", "errors"].contains($0) }) {
            action = switch words[i] { case "safe": .safe; case "out": .out; default: .error }
            words.remove(at: i)
            // "Glove error", "throwing error": still just an error
            if action == .error, i > 0, ["glove", "throwing", "throw", "fielding"].contains(words[i - 1]) {
                words.remove(at: i - 1)
            }
        }
        if words.isEmpty {
            guard drill != nil || playType != nil || intensity != nil || action != nil else { return nil }
            return VoiceCommand(fielder: nil, action: action, playType: playType, drill: drill, intensity: intensity)
        }
        // Every other word has to be the fielder, so talk like "nice play short" changes nothing
        guard let fielder = fielder(exactly: words, roster: roster) else { return nil }
        // A double play only starts at 3, 4, 5 or 6
        if let playType, !playType.allowed(for: fielder.position) { return nil }
        return VoiceCommand(fielder: fielder, action: action, playType: playType, drill: drill, intensity: intensity)
    }

    /// Words to help the recognizer: the numbers, positions, roster names and calls
    static func vocabulary(roster: [RosterName]) -> [String] {
        ["safe", "out", "error", "undo", "skip", "bad hop", "bad fungo", "no rep", "do over", "routine", "pressure", "hair on fire", "tag up", "home to first", "delivery and pop", "coming down",
         "stealing second", "get em at home", "going four", "turn two", "turning two", "roll it", "let's get two", "double play", "on the run", "backhand",
         "make it a backhand", "one hand", "one hander", "straight up", "Ghost Runner pause", "Ghost Runner resume"]
            + (1...9).map(String.init)
            + positionWords.map(\.phrase)
            + roster.map(\.name)
    }

    // MARK: Words

    /// Lowercased words with punctuation dropped; "1st" → "first"
    static func normalize(_ text: String) -> [String] {
        let lowered = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "-", with: " ")
        let words = lowered.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let joined = ["1st": "first", "2nd": "second", "3rd": "third",
                      "centerfield": "center field", "rightfield": "right field", "leftfield": "left field",
                      "shortstop": "short stop", "ghostrunner": "ghost runner", "ghostrunners": "ghost runner"]
        return words.flatMap { (joined[$0] ?? $0).split(separator: " ").map(String.init) }
    }

    /// The three intensities, and how they may come back from the recognizer
    private static let intensityPhrases: [(Intensity, [[String]])] = [
        (.hairOnFire, [["hair", "on", "fire"], ["hairs", "on", "fire"], ["hair", "is", "on", "fire"],
                       ["here", "on", "fire"], ["air", "on", "fire"], ["hare", "on", "fire"], ["hair", "fire"]]),
        (.pressure, [["pressure"], ["pressured"], ["pressures"]]),
        (.routine, [["routine"], ["routines"], ["routine", "play"]]),
    ]

    /// Throw the rep out: a bad fungo, a terrible hop
    private static let skipPhrases: Set<[String]> = [
        ["skip"], ["skip", "it"], ["skip", "that"], ["skip", "this", "one"], ["skipped"],
        ["bad", "hop"], ["bad", "hop", "skip"], ["bad", "fungo"], ["bad", "fungo", "skip"], ["bad", "fungo", "hit"],
        ["no", "rep"], ["no", "wrap"], ["norep"], ["do", "over"], ["doover"], ["do", "it", "over"],
    ]

    /// Words a coach may say around a call; skipped wherever they come. Longer phrases first.
    private static let fillers: [[String]] = [
        ["here", "we", "go", "again"], ["here", "we", "go"], ["lets", "go"], ["make", "it", "a"], ["make", "it"],
        ["all", "right"], ["give", "me"], ["this", "time"], ["this", "one"], ["one", "more"],
        ["okay"], ["ok"], ["alright"], ["allright"], ["now"], ["next"], ["lets"], ["let"], ["us"], ["and"],
        ["so"], ["at"], ["were"], ["we"], ["again"], ["then"], ["drill"],
    ]

    /// Drill names as they're said, keyed by their name in the drill list. "To" may come back as "2".
    private static let drillPhrases: [(String, [[String]])] = {
        func toVariants(_ a: String, _ b: String) -> [[String]] {
            ["to", "2", "too"].map { [a, $0, b] }
        }
        return [
            ("Home to 1st", toVariants("home", "first")),
            ("Home to 2nd", toVariants("home", "second")),
            ("Home to 3rd", toVariants("home", "third")),
            ("2nd to Home", toVariants("second", "home")),
            ("3rd to Home", toVariants("third", "home") + [
                ["get", "em", "at", "home"], ["get", "him", "at", "home"], ["get", "them", "at", "home"],
                ["get", "um", "at", "home"], ["getem", "at", "home"], ["gettem", "at", "home"],
                ["going", "for", "four"], ["going", "four"], ["going", "4"], ["going", "for"], ["going", "fore"],
                ["goin", "four"], ["goin", "4"], ["goin", "for"],
            ]),
            ("Tag up", [["tag", "up"], ["tagup"], ["tag", "ups"], ["tag", "it", "up"]]),
            ("Delivery + Pop (steal 2nd)", [
                ["delivery", "and", "pop"], ["delivery", "plus", "pop"], ["delivery", "pop"], ["delivery", "in", "pop"],
                ["pop", "and", "delivery"], ["pop", "plus", "delivery"], ["pop", "delivery"],
                ["steal", "second"], ["stealing", "second"], ["coming", "down"],
            ]),
        ]
    }()

    /// How each play can be called (and how it may come back from the recognizer).
    /// Longer phrases first, so "let's get two" isn't read as "get two" plus a stray word.
    private static let playPhrases: [(PlayType, [[String]])] = [
        (.doublePlay, [
            ["lets", "get", "two"], ["lets", "get", "2"], ["lets", "get", "to"], ["let", "us", "get", "two"],
            ["double", "play"], ["turning", "two"], ["turning", "2"], ["turning", "to"], ["turning", "too"],
            ["turnin", "two"], ["turnin", "2"], ["turn", "in", "two"], ["turn", "two"], ["turn", "2"], ["turn", "to"], ["turn", "too"], ["turn", "it"],
            ["get", "two"], ["get", "2"], ["get", "to"], ["roll", "it"], ["role", "it"], ["rollit"],
        ]),
        (.backhand, [
            ["make", "it", "a", "backhand"], ["make", "it", "a", "back", "hand"], ["make", "it", "backhand"],
            ["backhand"], ["back", "hand"], ["backhanded"], ["backhands"],
        ]),
        (.oneHand, [
            ["make", "it", "a", "one", "hander"], ["one", "handed"], ["one", "hand"], ["one", "hander"],
            ["onehanded"], ["onehand"], ["onehander"], ["1", "handed"], ["1", "hand"], ["1", "hander"],
            ["won", "hand"], ["won", "handed"],
        ]),
        (.onTheRun, [
            ["on", "the", "run"], ["on", "a", "run"], ["on", "the", "rum"], ["on", "the", "move"],
        ]),
        (.standard, [["straight", "up"]]),
    ]

    private static let pauseWords: Set = ["pause", "paws", "pas", "stop"]
    private static let resumeWords: Set = ["resume", "resumed", "start", "go"]

    /// Scorebook numbers, as digits or words
    private static let numberWords: [String: Int] = [
        "1": 1, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6, "7": 7, "8": 8, "9": 9,
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
    ]

    /// How a number said on its own can come back from the recognizer
    private static let soundAlikes: [String: Int] = [
        "won": 1, "to": 2, "too": 2, "for": 4, "fore": 4, "sex": 6, "sics": 6, "ate": 8,
    ]

    private static let positionWords: [(phrase: String, position: Position)] = [
        ("pitcher", .pitcher), ("catcher", .catcher),
        ("first base", .first), ("first baseman", .first), ("first", .first),
        ("second base", .second), ("second baseman", .second), ("second", .second),
        ("third base", .third), ("third baseman", .third), ("third", .third),
        ("short stop", .shortstop), ("short", .shortstop),
        ("left field", .left), ("left fielder", .left),
        ("center field", .center), ("center fielder", .center), ("center", .center),
        ("right field", .right), ("right fielder", .right),
    ]

    // MARK: Fielder

    /// The fielder when these words name one and nothing else: "6", "short stop", "Mia Lopez"
    private static func fielder(exactly words: [String], roster: [RosterName]) -> Fielder? {
        if words.count == 1, let n = numberWords[words[0]] ?? soundAlikes[words[0]] {
            return Position(number: n).map(Fielder.position)
        }
        if let entry = positionWords.first(where: { $0.phrase.split(separator: " ").map(String.init) == words }) {
            return .position(entry.position)
        }
        if let player = roster.first(where: { normalize($0.name) == words }) {
            return .player(player.id)
        }
        // A first name only one player has
        if words.count == 1 {
            let matches = roster.filter { normalize($0.name).first == words[0] }
            if matches.count == 1 { return .player(matches[0].id) }
        }
        return nil
    }

    private static func index(of phrase: [String], in words: [String]) -> Int? {
        guard !phrase.isEmpty, phrase.count <= words.count else { return nil }
        for i in 0...(words.count - phrase.count) where Array(words[i..<(i + phrase.count)]) == phrase {
            return i
        }
        return nil
    }
}
