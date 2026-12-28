import Foundation
import SwiftData

// MARK: - Ghost Runner Pro
//
// Pro records each rep: who was grop and whether they got the out. Everything Pro is behind
// `ProAccess.enabledKey` (off by default) and keeps its data in its own store, which isn't opened
// unless Pro is on, so the free app trains exactly as before.

enum ProAccess {
    /// Pro on or off (Settings). Only a subscriber or tester can turn it on; ProSubscription turns it
    /// on after a purchase and off when a subscription lapses.
    static let enabledKey = "proEnabled"

    /// Release builds (the Xcode Cloud "Release" workflow writes GRHidePro into Info.plist) leave Pro
    /// out completely until it launches: no Defensive Analytics, no Pro settings, no subscription
    /// screen, so App Store customers and App Review see only the basic app. Beta builds keep Pro.
    static let hidden = Bundle.main.object(forInfoDictionaryKey: "GRHidePro") as? Bool == true
}

/// When a rep is decided. Only "safe" needs calling; a rep with no call is an out ("out" also works).
enum RepCall {
    /// A rep with no "safe" becomes an out this long after the buzzer (or at the next bat strike)
    static let callAfterBuzzer: TimeInterval = 8
    /// A late "safe" or "out" still fixes the rep just logged, until the next bat strike
    static let lateCall: TimeInterval = 15

    /// When an uncalled rep is logged as an out
    static func outDeadline(start: Date, runnerTime: Double) -> Date {
        start.addingTimeInterval(runnerTime + callAfterBuzzer)
    }

    static func canChange(loggedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(loggedAt) <= lateCall
    }
}

/// Defensive positions, in scorebook order
enum Position: String, CaseIterable, Identifiable, Codable {
    case pitcher = "P", catcher = "C", first = "1B", second = "2B", third = "3B"
    case shortstop = "SS", left = "LF", center = "CF", right = "RF"

    var id: String { rawValue }

    /// Scorebook number: pitcher 1 … right field 9
    var number: Int { Self.allCases.firstIndex(of: self)! + 1 }

    init?(number: Int) {
        guard (1...9).contains(number) else { return nil }
        self = Self.allCases[number - 1]
    }

    /// "6 · Shortstop"
    var numberedTitle: String { "\(number) · \(title)" }

    var title: String {
        switch self {
        case .pitcher: "Pitcher"
        case .catcher: "Catcher"
        case .first: "1st base"
        case .second: "2nd base"
        case .third: "3rd base"
        case .shortstop: "Shortstop"
        case .left: "Left field"
        case .center: "Center field"
        case .right: "Right field"
        }
    }
}

/// Double plays the coach can call. Where the ball is fielded decides the route:
/// 5-4-3, 6-4-3, 4-6-3, 3-6-4. The ghost runner is the batter going to first.
enum DoublePlay {
    /// "Turn two" then a number within this long is that double play
    static let followUp: TimeInterval = 4

    /// Fielded at, in the order they're listed
    static let starts: [Position] = [.third, .shortstop, .second, .first]

    static func route(from start: Position) -> [Position]? {
        switch start {
        case .third: [.third, .second, .first]
        case .shortstop: [.shortstop, .second, .first]
        case .second: [.second, .shortstop, .first]
        case .first: [.first, .shortstop, .second]
        default: nil
        }
    }

    /// "6-4-3"
    static func name(from start: Position) -> String? {
        route(from: start)?.map { String($0.number) }.joined(separator: "-")
    }

    /// "six four three", for Say it back
    static func spoken(from start: Position) -> String? {
        let words = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        return route(from: start)?.map { words[$0.number] }.joined(separator: " ")
    }
}

/// The kind of play the coach called. Play types are called in the Home to 1st drill only;
/// every other drill (and Home to 1st with nothing called) is a standard play.
enum PlayType: String, CaseIterable, Identifiable {
    case standard, onTheRun, backhand, oneHand, doublePlay

    /// The drill play types are called in
    static let drill = "Home to 1st"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "Straight up"
        case .onTheRun: "On the run"
        case .backhand: "Backhand"
        case .oneHand: "One hand"
        case .doublePlay: "Double play"
        }
    }

    /// Whether this play can be made from that spot (double plays start at 3, 4, 5 or 6)
    func allowed(for position: Position?) -> Bool {
        guard self == .doublePlay else { return true }
        return position.flatMap(DoublePlay.route(from:)) != nil
    }
}

/// How the rep ended. An error isn't an out, so it counts against GROP like a safe, but it's
/// kept apart so the report can show errors. (Glove and throwing errors are from older test builds.)
enum RepOutcome: String, CaseIterable, Codable {
    case out, safe, error, gloveError, throwingError

    var title: String {
        switch self {
        case .out: "Out"
        case .safe: "Safe"
        case .error: "Error"
        case .gloveError: "Glove error"
        case .throwingError: "Throwing error"
        }
    }

    var isError: Bool { self == .error || self == .gloveError || self == .throwingError }

    var isOut: Bool { self == .out }
}

// MARK: - Stored data
// Every property has a default and relationships are avoided, so the store can sync with iCloud later.

@Model
final class Team {
    var id: UUID = UUID()
    /// "Storm 12U"
    var name: String = ""
    var sportRaw: String = Sport.baseball.rawValue
    /// Age group, as in the training screen's list
    var category: String = ""
    var createdAt: Date = Date()

    init(name: String, sport: Sport, category: String) {
        self.name = name
        self.sportRaw = sport.rawValue
        self.category = category
    }

    var sport: Sport { Sport(rawValue: sportRaw) ?? .baseball }
}

@Model
final class Player {
    var id: UUID = UUID()
    var name: String = ""
    /// Jersey number, optional
    var number: String = ""
    /// Main position (Position raw value), optional
    var positionRaw: String = ""
    var createdAt: Date = Date()
    /// The player's sport and age group; picking the player sets the drills to this level.
    /// Empty for players added before levels.
    var sportRaw: String = ""
    var category: String = ""

    init(name: String, number: String = "", position: Position? = nil, sport: Sport? = nil, category: String = "") {
        self.name = name
        self.number = number
        self.positionRaw = position?.rawValue ?? ""
        self.sportRaw = sport?.rawValue ?? ""
        self.category = category
    }

    var sport: Sport? { Sport(rawValue: sportRaw) }

    /// "Baseball · 13U (54/80)", or nil before a level is set
    var levelTitle: String? {
        guard let sport, !category.isEmpty else { return nil }
        return "\(sport.title) · \(category)"
    }

    var position: Position? {
        get { Position(rawValue: positionRaw) }
        set { positionRaw = newValue?.rawValue ?? "" }
    }

    /// "Jake #7"
    var displayName: String { number.isEmpty ? name : "\(name) #\(number)" }
}

@Model
final class Rep {
    var id: UUID = UUID()
    var date: Date = Date()
    /// Who was grop; nil for the whole team
    var playerID: UUID?
    /// The player's name when the rep was logged, so history reads right after a rename or delete
    var playerName: String = ""
    var positionRaw: String = ""
    var sportRaw: String = ""
    var category: String = ""
    var drill: String = ""
    var intensityRaw: String = ""
    /// Ghost runner time in seconds
    var runnerTime: Double = 0
    var usedCustomTime: Bool = false
    var outcomeRaw: String = RepOutcome.out.rawValue
    /// "6-4-3" for a double play rep; empty otherwise
    var play: String = ""
    /// PlayType raw value; empty in reps from before play types
    var playTypeRaw: String = ""
    /// The player profile this rep was private training for: its id, or "" for team reps.
    /// A plain string because a live query filtered on an optional field redrew the screen endlessly.
    var profileKey: String = ""
    /// The named team this rep was for: its id, or "" (a player's private training, or a team rep from
    /// before named teams, which is listed by its level)
    var teamKey: String = ""

    init(_ pending: PendingRep, outcome: RepOutcome, at date: Date = Date()) {
        self.date = date
        self.playerID = pending.fielder.playerID
        self.playerName = pending.playerName
        self.positionRaw = pending.positionCode
        self.play = pending.play
        self.playTypeRaw = pending.playType.rawValue
        self.profileKey = pending.profileID?.uuidString ?? ""
        self.teamKey = pending.teamID?.uuidString ?? ""
        self.sportRaw = pending.sport.rawValue
        self.category = pending.category
        self.drill = pending.drill
        self.intensityRaw = pending.intensity.rawValue
        self.runnerTime = pending.runnerTime
        self.usedCustomTime = pending.usedCustomTime
        self.outcomeRaw = outcome.rawValue
    }

    var outcome: RepOutcome { RepOutcome(rawValue: outcomeRaw) ?? .out }
    var position: Position? { Position(rawValue: positionRaw) }
    var intensity: Intensity? { Intensity(rawValue: intensityRaw) }

    var playType: PlayType {
        PlayType(rawValue: playTypeRaw) ?? (play.isEmpty ? .standard : .doublePlay)
    }

    /// "6 · Shortstop", "6 · Shortstop · Backhand", "6-4-3 double play", or "Team"
    var fielderLabel: String {
        if playType == .doublePlay, !play.isEmpty { return "\(play) double play" }
        if positionRaw == Fielder.outfieldCode { return "Outfield" }
        let who = switch (playerName.isEmpty, position) {
        case (false, let position?): "\(playerName) · \(position.rawValue)"
        case (false, nil): playerName
        case (true, let position?): position.numberedTitle
        case (true, nil): "Team"
        }
        return playType == .standard ? who : "\(who) · \(playType.title)"
    }
}

// MARK: - Who's grop

/// How a call changes who's grop and the play; both stick until changed. A new fielder keeps the
/// play ("make it a backhand" at third, then "6": still a backhand). A play called without a fielder
/// that can't be made there ("turn two" with 8 up) waits for a number; a carried play that can't be made
/// at the new spot (a double play moving to the outfield) goes back to straight up.
enum CallChange {
    static func apply(fielder named: Fielder?, playType called: PlayType?,
                      to current: (fielder: Fielder, playType: PlayType)) -> (fielder: Fielder, playType: PlayType) {
        let fielder = named ?? current.fielder
        var type = called ?? current.playType
        if !type.allowed(for: fielder.position) {
            type = named == nil ? current.playType : .standard
        }
        return (fielder, type)
    }
}

/// Who fields in each drill. Home to 2nd, Home to 3rd, 2nd to Home and Tag up are throws from the
/// outfield, so they're simply "Outfield". Delivery + Pop has its own pick (the catcher to start) and
/// every other drill uses the coach's called position, so switching drills never leaves the wrong one up.
/// Backyard: the Home to 1st or 3rd to Home time scaled down to a small space, from two distances the
/// coach measures.
///
/// A full-field time is three parts: the ball's trip from the bat to the fielder, fielding and getting
/// rid of it, and the throw (to first, or home with the infield drawn in). In a backyard only the two trips get shorter, so they're worked out
/// again at the level's ball and throw speeds, and the fielding-and-transfer part stays as it was.
/// Field distances and speeds are for a 90-ft field and scale with the level's base length (bigger
/// field, bigger kids), so the full-field trips take the same time at every level.
enum Backyard {
    /// The drills it scales
    static let drills: Set = [PlayType.drill, thirdToHome]
    /// Who can field in a backyard: the four infield spots, in scorebook order
    static let positions: [Position] = [.first, .second, .third, .shortstop]
    static let thirdToHome = "3rd to Home"

    /// Home plate to where each infielder plays, on a 90-ft field: normal depth for Home to 1st,
    /// drawn in for a play at the plate
    static let fielderFeet90: [Position: Double] = [
        .pitcher: 60, .catcher: 10, .first: 100, .second: 135, .shortstop: 140, .third: 110,
    ]
    static let fielderFeetDrawnIn90: [Position: Double] = [
        .pitcher: 55, .catcher: 10, .first: 75, .second: 100, .shortstop: 100, .third: 75,
    ]
    /// Each infielder's throw to first, on a 90-ft field; throws home go back the way the ball came
    static let throwFeet90: [Position: Double] = [
        .pitcher: 70, .catcher: 90, .first: 15, .second: 75, .shortstop: 125, .third: 127,
    ]
    /// Average ground ball and infield throw on a 90-ft field, ft/s (about 51 and 72 mph)
    static let ballSpeed90 = 75.0
    static let throwSpeed90 = 105.0
    /// Fielding and transfer never take less than this
    static let minimumTransfer = 0.6

    /// The base length in an age group's name, "9U–10U (46/65)" → 65; softball fields are 60 ft
    static func baseFeet(sport: Sport, category: String) -> Double {
        guard sport == .baseball,
              let slash = category.lastIndex(of: "/"), let close = category.lastIndex(of: ")"), slash < close,
              let feet = Double(category[category.index(after: slash)..<close]) else { return 60 }
        return feet
    }

    /// The backyard time, to a tenth: `full` is the level's time for `drill` (Home to 1st or 3rd to
    /// Home); the position is who's fielding (shortstop when it's the whole team or an outfielder).
    /// Distances longer than the real ones count as the real ones, so the time never goes above `full`.
    static func time(full: Double, drill: String = PlayType.drill, position: Position?, sport: Sport,
                     category: String, toFielder: Double, throwFeet: Double) -> Double {
        let spot = position.flatMap { fielderFeet90[$0] != nil ? $0 : nil } ?? .shortstop
        let scale = baseFeet(sport: sport, category: category) / 90
        let atHome = drill == thirdToHome
        let fieldBall = (atHome ? fielderFeetDrawnIn90 : fielderFeet90)[spot]! * scale
        let fieldThrow = atHome ? fieldBall : throwFeet90[spot]! * scale
        let ballSpeed = ballSpeed90 * scale, throwSpeed = throwSpeed90 * scale
        let transfer = max(full - fieldBall / ballSpeed - fieldThrow / throwSpeed, minimumTransfer)
        let seconds = transfer + min(max(toFielder, 0), fieldBall) / ballSpeed
            + min(max(throwFeet, 0), fieldThrow) / throwSpeed
        return min((seconds * 10).rounded() / 10, full)
    }
}

enum DrillFielding {
    static let outfieldDrills: Set = ["Home to 2nd", "Home to 3rd", "2nd to Home", "Tag up"]

    enum Kind: Equatable {
        /// Fixed: the outfield
        case outfield
        /// Delivery + Pop's own pick
        case stealing
        /// The coach's called position
        case called
    }

    static func kind(for drill: String) -> Kind {
        if outfieldDrills.contains(drill) { return .outfield }
        if drill == RepBreakdown.stealDrill { return .stealing }
        return .called
    }
}

/// Guesses a team's age group from its name ("SC Heat 9U" → 9U–10U), so a new team doesn't start
/// on the default level
enum LevelGuess {
    static func category(from name: String, sport: Sport) -> String? {
        let categories = StandardTimes.table(for: sport).categories
        let lower = name.lowercased()
        // "9U", "12u", "14 U"
        if let match = lower.firstMatch(of: /(\d{1,2})\s*u\b/), let age = Int(match.1) {
            return categories.first { ages(in: $0).contains(age) }
        }
        let words = Set(lower.split { !$0.isLetter }.map(String.init))
        let keywords: [(Set<String>, String)] = [
            (["frosh", "freshman", "freshmen"], "Frosh"),
            (["hs", "varsity", "jv", "high"], "High school"),
            (["college", "collegiate", "pro", "elite"], "College"),
        ]
        for (keys, prefix) in keywords where !keys.isDisjoint(with: words) {
            if let found = categories.first(where: { $0.hasPrefix(prefix) }) { return found }
        }
        return nil
    }

    /// The ages a level covers: "9U–10U (46/65)" → 9...10, "13U (54/80)" → 13...13
    static func ages(in category: String) -> ClosedRange<Int> {
        let numbers = category.matches(of: /(\d{1,2})U/).compactMap { Int($0.1) }
        // A level without ages (High school, Frosh) matches no age
        guard let low = numbers.min(), let high = numbers.max() else { return 99...99 }
        return low...high
    }
}

/// The coach's pick of who is up: the whole team, a position, or a player. Saved as a string.
enum Fielder: Equatable {
    case team
    case position(Position)
    /// The outfield as a whole: the drills where the throw comes from the outfield
    case outfield
    case player(UUID)

    /// What reps fielded by the outfield store as their position
    static let outfieldCode = "OF"

    /// Saved by the build before play types: a double play fielded at that position
    static let legacyDoublePlayPrefix = "doublePlay:"

    init(rawValue: String) {
        if rawValue.hasPrefix("position:"), let p = Position(rawValue: String(rawValue.dropFirst(9))) {
            self = .position(p)
        } else if rawValue.hasPrefix(Self.legacyDoublePlayPrefix),
                  let p = Position(rawValue: String(rawValue.dropFirst(Self.legacyDoublePlayPrefix.count))) {
            self = .position(p)
        } else if rawValue == "outfield" {
            self = .outfield
        } else if rawValue.hasPrefix("player:"), let id = UUID(uuidString: String(rawValue.dropFirst(7))) {
            self = .player(id)
        } else {
            self = .team
        }
    }

    var rawValue: String {
        switch self {
        case .team: "team"
        case .position(let p): "position:\(p.rawValue)"
        case .outfield: "outfield"
        case .player(let id): "player:\(id.uuidString)"
        }
    }

    var position: Position? {
        if case .position(let p) = self { return p }
        return nil
    }

    /// "Whole team" or "6 · Shortstop" (players aren't shown for now)
    var title: String {
        switch self {
        case .team, .player: "Whole team"
        case .position(let p): p.numberedTitle
        case .outfield: "Outfield"
        }
    }

    var playerID: UUID? {
        if case .player(let id) = self { return id }
        return nil
    }
}

/// A rep that has started (the bat strike) but has no outcome yet. Captures the setup at that moment.
struct PendingRep: Equatable {
    let fielder: Fielder
    let playerName: String
    let position: Position?
    /// What the rep stores: "SS", "OF" for the outfield, or empty for the whole team
    let positionCode: String
    let playType: PlayType
    /// Private training for this player profile; nil for the team
    let profileID: UUID?
    /// The named team; nil for a player, or a team without a name yet
    let teamID: UUID?
    /// "6-4-3" for a double play; empty otherwise
    let play: String
    let sport: Sport
    let category: String
    let drill: String
    let intensity: Intensity
    let runnerTime: Double
    let usedCustomTime: Bool

    init(fielder: Fielder, playType: PlayType = .standard, profileID: UUID? = nil, teamID: UUID? = nil,
         players: [Player], sport: Sport, category: String, drill: String, intensity: Intensity,
         runnerTime: Double, usedCustomTime: Bool) {
        self.profileID = profileID
        // A rep is for a player or a team, never both
        self.teamID = profileID == nil ? teamID : nil
        // A player who has since been deleted counts for the team
        let player = fielder.playerID.flatMap { id in players.first { $0.id == id } }
        self.fielder = player == nil && fielder.playerID != nil ? .team : fielder
        self.playerName = player?.displayName ?? ""
        let position: Position? = switch fielder {
        case .position(let p): p
        case .player: player?.position
        case .team, .outfield: nil
        }
        self.position = position
        self.positionCode = fielder == .outfield ? Fielder.outfieldCode : position?.rawValue ?? ""
        // Play types only count in their drill, and only where the play can be made
        let type = drill == PlayType.drill && playType.allowed(for: position) ? playType : .standard
        self.playType = type
        self.play = type == .doublePlay ? position.flatMap(DoublePlay.name(from:)) ?? "" : ""
        self.sport = sport
        self.category = category
        self.drill = drill
        self.intensity = intensity
        self.runnerTime = runnerTime
        self.usedCustomTime = usedCustomTime
    }
}

extension PendingRep {
    /// The same rep credited to someone else, e.g. when the coach names the fielder in the call
    func crediting(_ fielder: Fielder, playType: PlayType, players: [Player]) -> PendingRep {
        PendingRep(fielder: fielder, playType: playType, profileID: profileID, teamID: teamID, players: players, sport: sport,
                   category: category, drill: drill, intensity: intensity, runnerTime: runnerTime,
                   usedCustomTime: usedCustomTime)
    }
}

// MARK: - Totals

struct RepTally: Equatable {
    var reps = 0
    var outs = 0
    var safe = 0
    /// Errors of any kind (also counted in neither outs nor safe)
    var errors = 0
    var gloveErrors = 0
    var throwingErrors = 0

    init(_ outcomes: [RepOutcome] = []) {
        for outcome in outcomes { add(outcome) }
    }

    mutating func add(_ outcome: RepOutcome) {
        reps += 1
        switch outcome {
        case .out: outs += 1
        case .safe: safe += 1
        case .error: errors += 1
        case .gloveError: gloveErrors += 1; errors += 1
        case .throwingError: throwingErrors += 1; errors += 1
        }
    }

    /// Share of reps that were outs, 0...1; nil with no reps
    var outRate: Double? { reps == 0 ? nil : Double(outs) / Double(reps) }

    /// "75%" or "—"
    var outRateText: String { outRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }

    /// Share of outs written the scorebook way: ".833", "1.000", or "—"
    var rateText: String {
        guard let outRate else { return "—" }
        let thousandths = Int((outRate * 1000).rounded())
        return thousandths >= 1000 ? "1.000" : String(format: ".%03d", thousandths)
    }
}

/// Routine, Pressure and Hair on fire are tracked apart, so a hard Hair on fire day never pulls down
/// the Routine baseline. Reps run on a custom time are their own bucket.
enum IntensityBucket: String, CaseIterable, Identifiable, Hashable {
    case routine, pressure, hairOnFire, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .routine: "Routine"
        case .pressure: "Pressure"
        case .hairOnFire: "Hair on fire"
        case .custom: "Custom"
        }
    }
}

struct IntensityGROP: Equatable, Identifiable {
    let bucket: IntensityBucket
    let grop: RepTally
    var id: IntensityBucket { bucket }
}

extension Rep {
    /// The player profile this rep was private training for; nil for team reps
    var profileID: UUID? { UUID(uuidString: profileKey) }

    /// Which intensity's numbers this rep counts in
    var bucket: IntensityBucket {
        if usedCustomTime { return .custom }
        return intensity.flatMap { IntensityBucket(rawValue: $0.rawValue) } ?? .routine
    }
}

/// What the analytics read from a rep. Reading stored reps over and over is slow (it made Progress
/// lag), so screens copy each rep into a `RepFact` once and do all the math on those copies.
protocol RepRecord {
    var date: Date { get }
    var outcome: RepOutcome { get }
    var bucket: IntensityBucket { get }
    var playType: PlayType { get }
    /// "6-4-3" for a double play
    var play: String { get }
    var drill: String { get }
    var position: Position? { get }
    var sportRaw: String { get }
    var category: String { get }
    var profileKey: String { get }
    var teamKey: String { get }
}

extension Rep: RepRecord {}

/// A plain copy of a stored rep, read once
struct RepFact: RepRecord, Hashable {
    let date: Date
    let outcome: RepOutcome
    let bucket: IntensityBucket
    let playType: PlayType
    let play: String
    let drill: String
    let position: Position?
    let sportRaw: String
    let category: String
    let profileKey: String
    let teamKey: String

    init(_ rep: Rep) {
        date = rep.date
        outcome = rep.outcome
        bucket = rep.bucket
        playType = rep.playType
        play = rep.play
        drill = rep.drill
        position = rep.position
        sportRaw = rep.sportRaw
        category = rep.category
        profileKey = rep.profileKey
        teamKey = rep.teamKey
    }
}

extension Array where Element == Rep {
    /// Each rep read once, for the analytics
    var facts: [RepFact] { map(RepFact.init) }
}

/// Whose numbers a screen shows: a named team, a level's team reps from before it had a name, or one
/// player's private training
enum RepScope: Hashable, Identifiable {
    /// Team reps with no named team, listed by level
    case team(TeamLevel)
    case namedTeam(id: UUID, name: String)
    case player(id: UUID, name: String)

    var id: String {
        switch self {
        case .team(let level): "team|\(level.id)"
        case .namedTeam(let id, _): "named|\(id.uuidString)"
        case .player(let id, _): "player|\(id.uuidString)"
        }
    }

    /// "Baseball · 13U (54/80)", the team's name, or the player's name
    var title: String {
        switch self {
        case .team(let level): level.title
        case .namedTeam(_, let name), .player(_, let name): name
        }
    }

    /// The heading over the big number; the team or player's name is shown above it
    var gropLabel: String { "GHOST OUT PERCENTAGE" }

    /// Every rep in this scope
    var filter: Predicate<Rep> {
        switch self {
        case .team(let level):
            let sport = level.sportRaw
            let category = level.category
            return #Predicate<Rep> {
                $0.sportRaw == sport && $0.category == category && $0.profileKey == "" && $0.teamKey == ""
            }
        case .namedTeam(let id, _):
            let team = id.uuidString
            return #Predicate<Rep> { $0.teamKey == team }
        case .player(let id, _):
            let profile = id.uuidString
            return #Predicate<Rep> { $0.profileKey == profile }
        }
    }

    /// This scope's reps on one day
    func filter(from start: Date, to end: Date) -> Predicate<Rep> {
        switch self {
        case .team(let level):
            let sport = level.sportRaw
            let category = level.category
            return #Predicate<Rep> {
                $0.date >= start && $0.date < end && $0.sportRaw == sport && $0.category == category
                    && $0.profileKey == "" && $0.teamKey == ""
            }
        case .namedTeam(let id, _):
            let team = id.uuidString
            return #Predicate<Rep> { $0.date >= start && $0.date < end && $0.teamKey == team }
        case .player(let id, _):
            let profile = id.uuidString
            return #Predicate<Rep> { $0.date >= start && $0.date < end && $0.profileKey == profile }
        }
    }
}

/// A team's level: sport and age group. Coaches with several teams usually have them at different
/// levels, so history and reports are kept per level, never lumped together.
struct TeamLevel: Hashable, Identifiable {
    let sportRaw: String
    let category: String

    init(sportRaw: String, category: String) {
        self.sportRaw = sportRaw
        self.category = category
    }

    init(_ rep: some RepRecord) {
        self.init(sportRaw: rep.sportRaw, category: rep.category)
    }

    var id: String { "\(sportRaw)|\(category)" }

    /// "Baseball · 13U (54/80)"
    var title: String {
        let sport = Sport(rawValue: sportRaw)?.title ?? sportRaw.capitalized
        return category.isEmpty ? sport : "\(sport) · \(category)"
    }
}

/// A practice day's reps grouped for the report
enum RepBreakdown {
    struct LevelSummary: Identifiable {
        let level: TeamLevel
        /// GROP over every practice at this level, one per intensity
        let byIntensity: [IntensityGROP]
        let reps: Int
        let lastPractice: Date
        var id: String { level.id }
    }

    /// One summary per level, most recently practiced first
    static func levels<R: RepRecord>(_ reps: [R]) -> [LevelSummary] {
        Dictionary(grouping: reps) { TeamLevel($0) }.map { level, these in
            LevelSummary(level: level, byIntensity: gropByIntensity(these), reps: these.count,
                         lastPractice: these.map(\.date).max() ?? .distantPast)
        }
        .sorted { $0.lastPractice > $1.lastPractice }
    }

    struct DaySummary: Identifiable {
        let day: Date
        /// All intensities together; only for the trend, which is already scoped to one intensity
        let grop: RepTally
        let byIntensity: [IntensityGROP]
        let reps: Int
        var id: Date { day }
    }

    /// One summary per practice day, newest first
    static func days<R: RepRecord>(_ reps: [R], calendar: Calendar = .current) -> [DaySummary] {
        Dictionary(grouping: reps) { calendar.startOfDay(for: $0.date) }
            .map { DaySummary(day: $0, grop: gropTally($1), byIntensity: gropByIntensity($1), reps: $1.count) }
            .sorted { $0.day > $1.day }
    }

    /// GROP, Ghost Runner Out Percentage: how often the defense gets the out against the ghost runner.
    /// It isn't fielding % (fielding the ball cleanly); it's outs made. It counts Home to 1st plays that
    /// aren't double plays; every other rep (double plays,
    /// stealing, tag ups, throws home) still shows in its own number but doesn't count against it
    static func countsForGROP(_ rep: some RepRecord) -> Bool {
        rep.drill == PlayType.drill && rep.playType != .doublePlay
    }

    static func gropTally<R: RepRecord>(_ reps: [R]) -> RepTally {
        RepTally(reps.filter { countsForGROP($0) }.map(\.outcome))
    }

    /// GROP for each intensity that has GROP reps, in Routine → Pressure → Hair on fire → Custom order
    static func gropByIntensity<R: RepRecord>(_ reps: [R]) -> [IntensityGROP] {
        IntensityBucket.allCases.compactMap { bucket in
            let tally = gropTally(reps.filter { $0.bucket == bucket })
            return tally.reps > 0 ? IntensityGROP(bucket: bucket, grop: tally) : nil
        }
    }

    /// Intensities used in these reps (any drill), in the usual order
    static func buckets<R: RepRecord>(_ reps: [R]) -> [IntensityBucket] {
        let used = Set(reps.map(\.bucket))
        return IntensityBucket.allCases.filter(used.contains)
    }

    /// Double plays turned; nil when there were none
    static func doublePlays<R: RepRecord>(_ reps: [R]) -> RepTally? {
        let turned = reps.filter { $0.playType == .doublePlay }
        return turned.isEmpty ? nil : RepTally(turned.map(\.outcome))
    }

    struct Row: Equatable, Identifiable {
        let title: String
        let tally: RepTally
        /// Indented under the row above (double play routes)
        var isDetail = false
        var id: String { title }
    }

    /// GROP per position (in scorebook order), then reps with no position as "Whole team"
    static func byPosition<R: RepRecord>(_ reps: [R]) -> [Row] {
        let grouped = Dictionary(grouping: reps.filter { countsForGROP($0) }) { $0.position }
        var rows = Position.allCases.compactMap { position in
            grouped[position].map { Row(title: position.numberedTitle, tally: RepTally($0.map(\.outcome))) }
        }
        if let team = grouped[nil] {
            rows.append(Row(title: "Whole team", tally: RepTally(team.map(\.outcome))))
        }
        return rows
    }

    /// One row per play type that was used; double plays also split by route ("6-4-3")
    static func byPlayType<R: RepRecord>(_ reps: [R]) -> [Row] {
        var rows: [Row] = []
        for type in PlayType.allCases {
            let ofType = reps.filter { $0.playType == type }
            guard !ofType.isEmpty else { continue }
            rows.append(Row(title: type.title, tally: RepTally(ofType.map(\.outcome))))
            if type == .doublePlay {
                // Today's routes in their usual order, then any older ones (3-6-3 from earlier builds)
                let routes = Dictionary(grouping: ofType) { $0.play }
                let known = DoublePlay.starts.compactMap(DoublePlay.name(from:))
                let order = known.filter { routes[$0] != nil } + routes.keys.filter { !known.contains($0) && !$0.isEmpty }.sorted()
                for name in order {
                    rows.append(Row(title: name, tally: RepTally(routes[name]!.map(\.outcome)), isDetail: true))
                }
            }
        }
        return rows
    }

    /// The drill for throwing out a runner stealing second
    static let stealDrill = "Delivery + Pop (steal 2nd)"

    /// One row per drill, in the drill list's order; stealing reps read as "Caught stealing"
    static func byDrill<R: RepRecord>(_ reps: [R]) -> [Row] {
        let grouped = Dictionary(grouping: reps) { $0.drill }
        let known = StandardTimes.baseball.drills
        let order = known.filter { grouped[$0] != nil } + grouped.keys.filter { !known.contains($0) }.sorted()
        return order.map { drill in
            Row(title: drill == stealDrill ? "Caught stealing" : drill,
                tally: RepTally(grouped[drill]!.map(\.outcome)))
        }
    }

    /// Throwing out the ghost runner stealing second; nil when there were no stealing reps
    static func caughtStealing<R: RepRecord>(_ reps: [R]) -> RepTally? {
        let steals = reps.filter { $0.drill == stealDrill }
        return steals.isEmpty ? nil : RepTally(steals.map(\.outcome))
    }
}

// MARK: - Store

/// Opens Pro's own database the first time Pro needs it. The free app never opens it.
@MainActor
final class ProStore {
    static let shared = ProStore()

    /// The app's iCloud container (added under Signing & Capabilities → iCloud → CloudKit)
    static let iCloudContainer = "iCloud.ghostrunner-llc.Ghost-Runner-1-0"

    /// iCloud is only tried when the build says the iCloud capability is set up (the GRICloudSync
    /// Info.plist key). Asking for a container the app isn't signed for doesn't fail politely: iOS
    /// stops the app. So without the key, Pro keeps its data on the phone as before.
    static var iCloudSetUp: Bool {
        #if targetEnvironment(simulator)
        // Simulator builds for testing aren't signed for iCloud
        return false
        #else
        return Bundle.main.object(forInfoDictionaryKey: "GRICloudSync") as? Bool == true
        #endif
    }

    private var opened: ModelContainer?
    private let inMemory: Bool
    /// True when the database opened with iCloud backup and sync
    private(set) var backsUpToICloud = false

    init(inMemory: Bool = false) {
        self.inMemory = inMemory
    }

    /// nil if the database can't be opened; Pro then simply doesn't record.
    /// Backs up and syncs through the person's private iCloud when the app has the iCloud capability;
    /// otherwise (or if that fails) it's the same database kept on this phone only, as before.
    var container: ModelContainer? {
        if let opened { return opened }
        let schema = Schema([Player.self, Rep.self, Team.self])
        if !inMemory, Self.iCloudSetUp {
            let cloud = ModelConfiguration("GhostRunnerPro", schema: schema,
                                           cloudKitDatabase: .private(Self.iCloudContainer))
            if let container = try? ModelContainer(for: schema, configurations: cloud) {
                opened = container
                backsUpToICloud = true
                return container
            }
        }
        let local = ModelConfiguration("GhostRunnerPro", schema: schema, isStoredInMemoryOnly: inMemory,
                                       cloudKitDatabase: .none)
        opened = try? ModelContainer(for: schema, configurations: local)
        return opened
    }

    /// For Settings: whether reps are being backed up, and if not, why
    var backupStatus: String {
        guard container != nil else { return "Pro data isn\u{2019}t available" }
        if !backsUpToICloud { return "On this iPhone only" }
        return FileManager.default.ubiquityIdentityToken == nil
            ? "Sign in to iCloud in Settings to back up"
            : "Backed up to iCloud"
    }

    func teams() -> [Team] {
        guard let context = container?.mainContext else { return [] }
        let all = (try? context.fetch(FetchDescriptor<Team>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        return all
    }

    /// Names an existing level group: creates the team and moves that level's unnamed team reps to it
    @discardableResult
    func name(_ level: TeamLevel, as name: String) -> Team? {
        guard let context = container?.mainContext, let sport = Sport(rawValue: level.sportRaw) else { return nil }
        let team = Team(name: name, sport: sport, category: level.category)
        context.insert(team)
        let reps = (try? context.fetch(FetchDescriptor<Rep>(predicate: RepScope.team(level).filter))) ?? []
        for rep in reps { rep.teamKey = team.id.uuidString }
        try? context.save()
        return team
    }

    func players() -> [Player] {
        guard let context = container?.mainContext else { return [] }
        let all = (try? context.fetch(FetchDescriptor<Player>())) ?? []
        return all.sorted(by: Self.rosterOrder)
    }

    /// Saves the rep and returns it (for Undo)
    @discardableResult
    func record(_ pending: PendingRep, outcome: RepOutcome, at date: Date = Date()) -> Rep? {
        guard let context = container?.mainContext else { return nil }
        let rep = Rep(pending, outcome: outcome, at: date)
        context.insert(rep)
        try? context.save()
        return rep
    }

    func change(_ rep: Rep, to outcome: RepOutcome) {
        rep.outcomeRaw = outcome.rawValue
        try? container?.mainContext.save()
    }

    func delete(_ rep: Rep) {
        guard let context = container?.mainContext else { return }
        context.delete(rep)
        try? context.save()
    }

    /// Roster order: numbered players by number, then everyone else by name
    nonisolated static func rosterOrder(_ a: Player, _ b: Player) -> Bool {
        switch (Int(a.number), Int(b.number)) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

// MARK: - Progress

/// A team level's progress over time: GROP per practice, change over a date range, and two
/// practices compared side by side
enum TeamProgress {
    enum Range: String, CaseIterable, Identifiable {
        case days30 = "30 days"
        case days90 = "90 days"
        case all = "All"

        var id: String { rawValue }

        var days: Int? {
            switch self {
            case .days30: 30
            case .days90: 90
            case .all: nil
            }
        }
    }

    struct Point: Identifiable, Equatable {
        let day: Date
        let grop: RepTally
        var id: Date { day }
        /// 0...1
        var rate: Double { grop.outRate ?? 0 }
    }

    /// Reps from the range's start (midnight, `days` days back) through now
    static func inRange<R: RepRecord>(_ reps: [R], _ range: Range, now: Date = Date(), calendar: Calendar = .current) -> [R] {
        guard let days = range.days,
              let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now))
        else { return reps }
        return reps.filter { $0.date >= start }
    }

    /// GROP per practice, oldest first; days with no GROP reps (only double plays, steals…) are left out
    static func trend<R: RepRecord>(_ reps: [R], calendar: Calendar = .current) -> [Point] {
        RepBreakdown.days(reps, calendar: calendar)
            .filter { $0.grop.reps > 0 }
            .map { Point(day: $0.day, grop: $0.grop) }
            .sorted { $0.day < $1.day }
    }

    struct Change: Equatable {
        let from: Double
        let to: Double
        /// "vs the 30 days before", "since Nov 12"
        let comparedWith: String
        var delta: Double { to - from }
    }

    /// 30 or 90 days: GROP in the range vs the same length of time just before it.
    /// All: the first practice vs the latest. nil when there's nothing to compare.
    static func change<R: RepRecord>(_ reps: [R], range: Range, now: Date = Date(), calendar: Calendar = .current) -> Change? {
        if let days = range.days {
            let current = RepBreakdown.gropTally(inRange(reps, range, now: now, calendar: calendar))
            guard let end = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)),
                  let start = calendar.date(byAdding: .day, value: -days, to: end) else { return nil }
            let before = RepBreakdown.gropTally(reps.filter { $0.date >= start && $0.date < end })
            guard let to = current.outRate, let from = before.outRate else { return nil }
            return Change(from: from, to: to, comparedWith: "vs the \(days) days before")
        }
        let points = trend(reps, calendar: calendar)
        guard let first = points.first, let last = points.last, first.day != last.day else { return nil }
        return Change(from: first.rate, to: last.rate,
                      comparedWith: "since \(first.day.formatted(.dateTime.month(.abbreviated).day()))")
    }

    enum Grouping: String, CaseIterable, Identifiable {
        case position = "By position"
        case playType = "By play type"
        var id: String { rawValue }
    }

    struct Comparison: Identifiable, Equatable {
        let title: String
        let before: RepTally?
        let after: RepTally?
        var id: String { title }

        var delta: Double? {
            guard let b = before?.outRate, let a = after?.outRate else { return nil }
            return a - b
        }
    }

    /// Two practices side by side, one row per position (GROP) or play type (out rate)
    static func compare<R: RepRecord>(before: [R], after: [R], by grouping: Grouping) -> [Comparison] {
        let rows: ([R]) -> [RepBreakdown.Row] = { reps in
            switch grouping {
            case .position: RepBreakdown.byPosition(reps)
            case .playType: RepBreakdown.byPlayType(reps).filter { !$0.isDetail }
            }
        }
        let b = rows(before), a = rows(after)
        // Keep the usual order: the later practice's rows, then any only the earlier one had
        let titles = a.map(\.title) + b.map(\.title).filter { t in !a.contains { $0.title == t } }
        return titles.map { title in
            Comparison(title: title, before: b.first { $0.title == title }?.tally,
                       after: a.first { $0.title == title }?.tally)
        }
    }

    /// "+.083", "−.042", "±.000"
    static func deltaText(_ delta: Double) -> String {
        let thousandths = Int((abs(delta) * 1000).rounded())
        let digits = thousandths >= 1000 ? "1.000" : String(format: ".%03d", thousandths)
        if thousandths == 0 { return "±" + digits }
        return (delta > 0 ? "+" : "\u{2212}") + digits
    }
}

extension RepTally {
    /// ".750" for a rate 0...1
    static func rateText(_ rate: Double) -> String {
        let thousandths = Int((rate * 1000).rounded())
        return thousandths >= 1000 ? "1.000" : String(format: ".%03d", thousandths)
    }
}
