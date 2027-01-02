import Foundation
import Combine

// MARK: - Game Break Challenge
//
// Tap the puck to start a hidden timer, tap again when you think the target time
// has passed. The target is the Routine Home to 1st time for the chosen sport and
// age group. Taps come from the puck as "HIT:<ms>", stamped with the puck's own
// millisecond clock, so Bluetooth delays don't affect the measured time.

/// A tap from the puck while it's in Game mode.
struct GameTap {
    /// Puck clock (CircuitPython supervisor.ticks_ms) when the tap was sampled; nil for simulated taps
    let puckMs: Int?
    /// Phone clock when the tap arrived, used if the puck time is missing
    let receivedAt: ContinuousClock.Instant
}

/// One timed attempt at the target time.
struct GameAttempt: Codable, Equatable {
    let elapsedMs: Int
    /// The target this attempt was aiming for
    let targetMs: Int

    init(elapsedMs: Int, targetMs: Int = GameBreakScoring.defaultTargetMs) {
        self.elapsedMs = elapsedMs
        self.targetMs = targetMs
    }

    /// Attempts saved before targets were selectable were all aiming for 4.000
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        elapsedMs = try c.decode(Int.self, forKey: .elapsedMs)
        targetMs = try c.decodeIfPresent(Int.self, forKey: .targetMs) ?? GameBreakScoring.defaultTargetMs
    }

    /// Negative is early, positive is late
    var errorMs: Int { elapsedMs - targetMs }
    var absErrorMs: Int { abs(errorMs) }
    var score: Int { GameBreakScoring.score(absErrorMs: absErrorMs) }
    var isPerfect: Bool { absErrorMs <= GameBreakScoring.perfectMs }

    /// Head-to-head comparison: higher score wins, the closer time breaks a tied score
    func beats(_ other: GameAttempt) -> Bool {
        score != other.score ? score > other.score : absErrorMs < other.absErrorMs
    }

    func ties(_ other: GameAttempt) -> Bool {
        score == other.score && absErrorMs == other.absErrorMs
    }
}

/// Best-of scoring: once a player has taken all their tries, the worst one is dropped, so one bad
/// turn (a fumble, a distraction) doesn't decide a match
enum BestOf {
    /// The scores that count: the best `keep` of them (all of them while there are no more than that)
    static func counted(_ scores: [Int], keep: Int) -> [Int] {
        Array(scores.sorted(by: >).prefix(keep))
    }

    static func total(_ scores: [Int], keep: Int) -> Int {
        counted(scores, keep: keep).reduce(0, +)
    }

    /// Average of the scores that count; nil before the first try
    static func average(_ scores: [Int], keep: Int) -> Double? {
        let counting = counted(scores, keep: keep)
        return counting.isEmpty ? nil : Double(counting.reduce(0, +)) / Double(counting.count)
    }

    /// Which tries are dropped (by index): the lowest beyond `keep`, the later one of equal scores;
    /// none until there are more tries than `keep`
    static func dropped(_ scores: [Int], keep: Int) -> Set<Int> {
        guard scores.count > keep else { return [] }
        let best = scores.indices.sorted { scores[$0] != scores[$1] ? scores[$0] > scores[$1] : $0 < $1 }
        return Set(best.dropFirst(keep))
    }
}

enum GameBreakScoring {
    /// The target before it became selectable; still used for older saved tournaments
    static let defaultTargetMs = 4000
    static let perfectMs = 10

    /// Score at each error (ms); straight lines in between, 0 beyond the last point.
    static let points: [(ms: Double, score: Double)] = [
        (10, 100), (25, 95), (50, 90), (100, 80), (200, 60), (500, 0),
    ]

    static func score(absErrorMs: Int) -> Int {
        let e = Double(absErrorMs)
        guard let first = points.first, let last = points.last else { return 0 }
        if e <= first.ms { return Int(first.score) }
        if e >= last.ms { return Int(last.score) }
        for (low, high) in zip(points, points.dropFirst()) where e <= high.ms {
            let fraction = (e - low.ms) / (high.ms - low.ms)
            return Int((low.score + fraction * (high.score - low.score)).rounded())
        }
        return 0
    }

    /// The puck's ticks_ms counter wraps every 2^29 ms (about 6.2 days).
    static let puckClockPeriod = 1 << 29

    /// Milliseconds from one puck clock reading to a later one, allowing for wraparound.
    static func puckElapsedMs(from start: Int, to end: Int) -> Int {
        (end - start) & (puckClockPeriod - 1)
    }

    /// "4.173"
    static func seconds(_ ms: Int) -> String {
        String(format: "%d.%03d", ms / 1000, ms % 1000)
    }
}

// MARK: - State machine

/// READY (green) -> first tap -> TIMING (dark, nothing shown) -> second tap -> RESULT (red),
/// then back to READY on its own so nobody has to touch the phone.
/// Green only appears once the puck has confirmed Game mode.
@MainActor
final class GameBreakEngine: ObservableObject {
    /// Taps this soon after the start are ignored (double taps, bounces)
    static let stopLockoutMs = 2500

    /// What this attempt is aiming for; set by the open screen
    var targetMs = GameBreakScoring.defaultTargetMs

    /// Short targets (fast softball age groups) keep at least 0.7 s after the lockout
    var lockoutMs: Int { min(Self.stopLockoutMs, targetMs - 700) }
    /// How long a result stays up before the next try starts automatically
    static let resultHoldSeconds = 3.0

    enum NotReady: Equatable {
        case disconnected
        case confirming
        /// Connected, but the puck never acknowledged GAME (older firmware)
        case needsFirmware
    }

    enum Phase: Equatable {
        case notReady(NotReady)
        case ready
        case timing
        case result(GameAttempt)
    }

    @Published private(set) var phase: Phase = .notReady(.disconnected)
    /// When the current result will be accepted automatically
    @Published private(set) var autoAdvanceAt: Date?

    /// Called once per attempt that counts (not for Redo); the open screen sets this
    var onAttemptAccepted: ((GameAttempt) -> Void)?

    private var startTap: GameTap?
    private var autoAdvance: DispatchWorkItem?
    /// nil when the puck (or the simulator) is ready to play
    private var unavailable: NotReady? = .disconnected

    func updateAvailability(connected: Bool, confirmed: Bool, failed: Bool, simulated: Bool) {
        let reason: NotReady?
        if simulated || (connected && confirmed) {
            reason = nil
        } else if !connected {
            reason = .disconnected
        } else if failed {
            reason = .needsFirmware
        } else {
            reason = .confirming
        }
        unavailable = reason

        switch phase {
        case .notReady:
            phase = reason.map(Phase.notReady) ?? .ready
        case .ready, .timing:
            // Losing the puck cancels an attempt in progress
            if let reason {
                startTap = nil
                phase = .notReady(reason)
            }
        case .result:
            break   // keep showing the result; accepting or redoing decides where to go
        }
    }

    func handleTap(_ tap: GameTap) {
        switch phase {
        case .ready:
            startTap = tap
            phase = .timing
        case .timing:
            guard let start = startTap else { return }
            let elapsed = Self.elapsedMs(from: start, to: tap)
            // A double tap or bounce right after the start can't end the attempt
            guard elapsed >= lockoutMs else { return }
            startTap = nil
            showResult(GameAttempt(elapsedMs: elapsed, targetMs: targetMs))
        case .notReady, .result:
            break   // taps while the result is showing are ignored
        }
    }

    private func showResult(_ attempt: GameAttempt) {
        phase = .result(attempt)
        let work = DispatchWorkItem { [weak self] in self?.acceptResult() }
        autoAdvance = work
        autoAdvanceAt = Date().addingTimeInterval(Self.resultHoldSeconds)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.resultHoldSeconds, execute: work)
    }

    private func cancelAutoAdvance() {
        autoAdvance?.cancel()
        autoAdvance = nil
        autoAdvanceAt = nil
    }

    private func leaveResult() {
        cancelAutoAdvance()
        phase = unavailable.map(Phase.notReady) ?? .ready
    }

    /// Cancels an accidental start
    func reset() {
        guard phase == .timing else { return }
        startTap = nil
        phase = .ready
    }

    /// The attempt counts; on to the next try (also happens automatically after the hold)
    func acceptResult() {
        guard case .result(let attempt) = phase else { return }
        leaveResult()
        onAttemptAccepted?(attempt)
    }

    /// Throws the attempt away, e.g. after an accidental tap; the same player goes again
    func redo() {
        guard case .result = phase else { return }
        leaveResult()
    }

    static func elapsedMs(from start: GameTap, to end: GameTap) -> Int {
        if let a = start.puckMs, let b = end.puckMs {
            return GameBreakScoring.puckElapsedMs(from: a, to: b)
        }
        let duration = end.receivedAt - start.receivedAt
        let (seconds, attoseconds) = duration.components
        return Int((Double(seconds) * 1000 + Double(attoseconds) / 1e15).rounded())
    }
}

// MARK: - Target

/// The Game Break target: the Routine Home to 1st time for a sport and age group.
struct GameBreakTarget: Equatable {
    static let drill = "Home to 1st"

    let sport: Sport
    let category: String

    /// The target in milliseconds, or nil if the table has no Home to 1st time for this age group
    var ms: Int? {
        StandardTimes.time(sport: sport, category: category, drill: Self.drill, intensity: .routine)
            .map { Int(($0 * 1000).rounded()) }
    }

    /// "Baseball · High school (60/90)"
    var label: String { "\(sport.title) · \(category)" }
}
