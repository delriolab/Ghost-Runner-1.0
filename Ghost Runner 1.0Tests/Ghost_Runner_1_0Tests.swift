//
//  Ghost_Runner_1_0Tests.swift
//  Ghost Runner 1.0Tests
//

import Foundation
import Testing
import SwiftData
@testable import Ghost_Runner_1_0

struct StandardTimesTests {

    @Test(arguments: Sport.allCases)
    func everySetupHasATime(sport: Sport) {
        let times = StandardTimes.table(for: sport)
        for category in times.categories {
            for drill in times.drills {
                for intensity in Intensity.allCases {
                    let time = StandardTimes.time(sport: sport, category: category, drill: drill, intensity: intensity)
                    #expect(time != nil, "\(sport.title) \(category) \(drill) \(intensity.title) has no time")
                    #expect((time ?? 0) > 0, "\(sport.title) \(category) \(drill) \(intensity.title) must be positive")
                }
            }
        }
    }

    @Test(arguments: Sport.allCases)
    func harderIntensityIsNeverSlower(sport: Sport) {
        let times = StandardTimes.table(for: sport)
        for (category, drills) in times.times {
            for (drill, set) in drills {
                #expect(set.routine >= set.pressure, "\(sport.title) \(category) \(drill): Routine faster than Pressure")
                #expect(set.pressure >= set.hairOnFire, "\(sport.title) \(category) \(drill): Pressure faster than Hair on fire")
            }
        }
    }

    @Test(arguments: Sport.allCases)
    func defaultsExist(sport: Sport) {
        let times = StandardTimes.table(for: sport)
        #expect(times.categories.contains(times.defaultCategory))
        #expect(times.drills.contains(StandardTimes.defaultDrill))
    }
}

struct BatteryTests {

    @Test func readsBatteryLevelByte() {
        #expect(BLEManager.batteryPercent(from: Data([82])) == 82)
        #expect(BLEManager.batteryPercent(from: Data([0])) == 0)
        #expect(BLEManager.batteryPercent(from: Data([100])) == 100)
    }

    @Test func clampsOutOfRangeAndIgnoresEmptyValues() {
        #expect(BLEManager.batteryPercent(from: Data([255])) == 100)
        #expect(BLEManager.batteryPercent(from: Data()) == nil)
        #expect(BLEManager.batteryPercent(from: nil) == nil)
    }

    @Test func lowBatteryAtOrBelowTwentyPercent() {
        #expect(BatteryDisplay.isLow(20))
        #expect(BatteryDisplay.isLow(5))
        #expect(!BatteryDisplay.isLow(21))
    }

    @Test func symbolTracksLevel() {
        #expect(BatteryDisplay.symbol(for: 5) == "battery.0percent")
        #expect(BatteryDisplay.symbol(for: 25) == "battery.25percent")
        #expect(BatteryDisplay.symbol(for: 50) == "battery.50percent")
        #expect(BatteryDisplay.symbol(for: 80) == "battery.75percent")
        #expect(BatteryDisplay.symbol(for: 100) == "battery.100percent")
    }
}

struct CustomTimeTests {

    @Test func stepsByFiveHundredths() {
        #expect(CustomTime.adjusted(4.30, bySteps: 1) == 4.35)
        #expect(CustomTime.adjusted(4.30, bySteps: -1) == 4.25)
        #expect(CustomTime.adjusted(4.30, bySteps: -6) == 4.00)
    }

    @Test func snapsOffStepValuesToTheNearestStep() {
        #expect(CustomTime.adjusted(4.32, bySteps: 0) == 4.30)
        #expect(CustomTime.adjusted(4.33, bySteps: 0) == 4.35)
    }

    @Test func staysWithinRange() {
        #expect(CustomTime.adjusted(CustomTime.range.lowerBound, bySteps: -1) == CustomTime.range.lowerBound)
        #expect(CustomTime.adjusted(CustomTime.range.upperBound, bySteps: 1) == CustomTime.range.upperBound)
        #expect(CustomTime.adjusted(0, bySteps: 0) == CustomTime.range.lowerBound)
    }

    @Test func batteryWarningAtOrBelowFifteenPercent() {
        #expect(BatteryDisplay.needsWarning(15))
        #expect(BatteryDisplay.needsWarning(3))
        #expect(!BatteryDisplay.needsWarning(16))
    }
}

private let T = GameBreakScoring.defaultTargetMs

struct GameBreakScoringTests {

    @Test func scoresMatchTheAgreedPoints() {
        #expect(GameBreakScoring.score(absErrorMs: 0) == 100)
        #expect(GameBreakScoring.score(absErrorMs: 10) == 100)
        #expect(GameBreakScoring.score(absErrorMs: 25) == 95)
        #expect(GameBreakScoring.score(absErrorMs: 50) == 90)
        #expect(GameBreakScoring.score(absErrorMs: 100) == 80)
        #expect(GameBreakScoring.score(absErrorMs: 200) == 60)
        #expect(GameBreakScoring.score(absErrorMs: 500) == 0)
        #expect(GameBreakScoring.score(absErrorMs: 900) == 0)
    }

    @Test func interpolatesBetweenPoints() {
        #expect(GameBreakScoring.score(absErrorMs: 27) == 95)   // 94.6
        #expect(GameBreakScoring.score(absErrorMs: 36) == 93)   // 92.8
        #expect(GameBreakScoring.score(absErrorMs: 350) == 30)
    }

    @Test func earlyAndLateScoreTheSame() {
        #expect(GameAttempt(elapsedMs: (T - 27)).score == GameAttempt(elapsedMs: (T + 27)).score)
        #expect(GameAttempt(elapsedMs: (T - 27)).errorMs == -27)
        #expect(GameAttempt(elapsedMs: (T + 36)).errorMs == 36)
        #expect(GameAttempt(elapsedMs: (T + 9)).isPerfect)
        #expect(!GameAttempt(elapsedMs: (T + 11)).isPerfect)
    }

    @Test func puckClockElapsedHandlesWraparound() {
        #expect(GameBreakScoring.puckElapsedMs(from: 3000, to: 7213) == 4213)
        let nearWrap = GameBreakScoring.puckClockPeriod - 1000
        #expect(GameBreakScoring.puckElapsedMs(from: nearWrap, to: 3200) == 4200)
    }

    @Test func formatsSeconds() {
        #expect(GameBreakScoring.seconds(4173) == "4.173")
        #expect(GameBreakScoring.seconds(27) == "0.027")
    }
}

@MainActor
struct GameBreakEngineTests {

    private func tap(_ ms: Int) -> GameTap { GameTap(puckMs: ms, receivedAt: .now) }

    @Test func readyOnlyAfterThePuckConfirmsGameMode() {
        let engine = GameBreakEngine()
        engine.updateAvailability(connected: true, confirmed: false, failed: false, simulated: false)
        #expect(engine.phase == .notReady(.confirming))
        engine.handleTap(tap(1000))
        #expect(engine.phase == .notReady(.confirming))   // taps ignored until confirmed
        engine.updateAvailability(connected: true, confirmed: true, failed: false, simulated: false)
        #expect(engine.phase == .ready)
    }

    @Test func noConfirmationMeansFirmwareUpdate() {
        let engine = GameBreakEngine()
        engine.updateAvailability(connected: true, confirmed: false, failed: true, simulated: false)
        #expect(engine.phase == .notReady(.needsFirmware))
    }

    @Test func twoTapsTimeAnAttemptFromThePuckClock() {
        let engine = GameBreakEngine()
        engine.updateAvailability(connected: true, confirmed: true, failed: false, simulated: false)
        engine.handleTap(tap(3000))
        #expect(engine.phase == .timing)
        engine.handleTap(tap(3000 + T - 27))
        #expect(engine.phase == .result(GameAttempt(elapsedMs: (T - 27))))
        engine.handleTap(tap(9000))                         // ignored while showing the result
        #expect(engine.phase == .result(GameAttempt(elapsedMs: (T - 27))))
        #expect(engine.autoAdvanceAt != nil)                // next try starts on its own
        engine.acceptResult()
        #expect(engine.phase == .ready)
        #expect(engine.autoAdvanceAt == nil)
    }

    @Test func doubleTapRightAfterTheStartIsIgnored() {
        let engine = GameBreakEngine()
        engine.updateAvailability(connected: true, confirmed: true, failed: false, simulated: false)
        engine.handleTap(tap(1000))
        engine.handleTap(tap(1080))                         // bounce
        engine.handleTap(tap(1000 + GameBreakEngine.stopLockoutMs - 1))   // still inside the lockout
        #expect(engine.phase == .timing)
        engine.handleTap(tap(1000 + T))
        #expect(engine.phase == .result(GameAttempt(elapsedMs: T)))
    }

    @Test func acceptedAttemptsAreReportedButRedoneOnesAreNot() {
        let engine = GameBreakEngine()
        var accepted: [GameAttempt] = []
        engine.onAttemptAccepted = { accepted.append($0) }
        engine.updateAvailability(connected: true, confirmed: true, failed: false, simulated: false)

        engine.handleTap(tap(0)); engine.handleTap(tap(GameBreakEngine.stopLockoutMs + 400))   // accidental early stop
        engine.redo()
        #expect(engine.phase == .ready)
        #expect(accepted.isEmpty)

        engine.handleTap(tap(10_000)); engine.handleTap(tap(10_000 + T - 10))
        engine.acceptResult()
        #expect(accepted == [GameAttempt(elapsedMs: (T - 10))])
    }

    @Test func resetCancelsAnAccidentalStart() {
        let engine = GameBreakEngine()
        engine.updateAvailability(connected: true, confirmed: true, failed: false, simulated: false)
        engine.handleTap(tap(100))
        engine.reset()
        #expect(engine.phase == .ready)
        engine.handleTap(tap(500))
        engine.handleTap(tap(500 + T))
        #expect(engine.phase == .result(GameAttempt(elapsedMs: T)))
    }

    @Test func disconnectCancelsAnAttempt() {
        let engine = GameBreakEngine()
        engine.updateAvailability(connected: true, confirmed: true, failed: false, simulated: false)
        engine.handleTap(tap(100))
        engine.updateAvailability(connected: false, confirmed: false, failed: false, simulated: false)
        #expect(engine.phase == .notReady(.disconnected))
        engine.updateAvailability(connected: true, confirmed: true, failed: false, simulated: false)
        #expect(engine.phase == .ready)                     // starts fresh, no stale first tap
    }
}

struct TournamentTests {

    private func attempt(_ errorMs: Int) -> GameAttempt { GameAttempt(elapsedMs: GameBreakScoring.defaultTargetMs + errorMs) }

    /// Plays the current turn with the error chosen for that player
    private func play(_ t: inout Tournament, _ errors: [String: Int]) {
        let turn = t.currentTurn!
        t.record(attempt(errors[t.players[turn.player]]!))
    }

    @Test func eachPlayerTakesAllThreeQualifyingTriesInARow() {
        var t = Tournament(players: ["A", "B", "C"])
        var order: [String] = []
        for _ in 0..<9 {
            order.append(t.players[t.currentTurn!.player])
            t.record(attempt(10))
        }
        #expect(order == ["A", "A", "A", "B", "B", "B", "C", "C", "C"])
    }

    @Test func topFourSeedIntoSemifinalsByAverageScore() {
        let errors = ["P1": 5, "P2": -12, "P3": 20, "P4": -30, "P5": 40, "P6": 80]
        var t = Tournament(players: ["P6", "P5", "P4", "P3", "P2", "P1"])
        for _ in 0..<18 { play(&t, errors) }
        #expect(t.seeds?.map { t.players[$0] } == ["P1", "P2", "P3", "P4"])
        #expect(t.semifinals.count == 2)
        #expect(t.players[t.semifinals[0].a] == "P1" && t.players[t.semifinals[0].b] == "P4")
        #expect(t.players[t.semifinals[1].a] == "P2" && t.players[t.semifinals[1].b] == "P3")
    }

    @Test func theWorstQualifyingTryIsDropped() {
        // Spotty: two perfect tries and a 0.200 miss (60); the miss is dropped, so 100.
        // Steady: three 0.030 misses (94 each): 94.
        var t = Tournament(players: ["Steady", "Spotty"])
        for e in [30, -30, 30] { t.record(attempt(e)) }
        for e in [0, 0, 200] { t.record(attempt(e)) }
        #expect(t.standings.map { t.players[$0.player] } == ["Spotty", "Steady"])
        #expect(t.standings.first?.averageScore == 100)
    }

    @Test func earlyAndLateDoNotCancelOut() {
        // 100 early then 100 late averages 100 off, not 0
        var t = Tournament(players: ["Swing", "Steady"])
        for e in [-100, 100, 0] { t.record(attempt(e)) }      // Swing: averages 0 signed, 67 ms off
        for e in [30, -30, 30] { t.record(attempt(e)) }       // Steady: 30 ms off
        #expect(t.standings.first.map { t.players[$0.player] } == "Steady")
    }

    @Test func semifinalPlayersTakeTheirTriesInARowAndChampionshipIsFourEach() {
        let errors = ["A": 5, "B": 30, "C": 45, "D": 60]        // scores 100, 94, 91, 88
        var t = Tournament(players: ["A", "B", "C", "D"])
        for _ in 0..<12 { play(&t, errors) }
        var semiOrder: [String] = []
        for _ in 0..<6 {
            semiOrder.append(t.players[t.currentTurn!.player])
            play(&t, errors)
        }
        #expect(semiOrder == ["A", "A", "A", "D", "D", "D"])
        for _ in 0..<6 { play(&t, errors) }
        #expect(t.championship?.attemptsEach == 4)
        #expect(t.championship?.countedEach == 3)
        for _ in 0..<8 { play(&t, errors) }
        #expect(t.champion.map { t.players[$0] } == "A")
        #expect(t.currentTurn == nil)
    }

    @Test func tiedMatchGoesToSuddenDeath() {
        var t = Tournament(players: ["A", "B"])
        for _ in 0..<6 { t.record(attempt(20)) }              // qualifying all tied -> both advance
        for _ in 0..<8 { t.record(attempt(20)) }              // championship tied
        #expect(t.championship?.inSuddenDeath == true)
        #expect(t.currentTurn?.detail == "Sudden death")
        t.record(attempt(15))                                   // A
        t.record(attempt(15))                                   // B: still tied
        #expect(t.champion == nil)
        t.record(attempt(8))                                    // A
        t.record(attempt(9))                                    // B
        #expect(t.champion.map { t.players[$0] } == "A")
    }

    @Test func tieForFourthGoesToBestAttemptThenSuddenDeath() {
        // D and E tie on average and best attempt for the last spot
        var t = Tournament(players: ["A", "B", "C", "D", "E"])
        let tries: [[Int]] = [[1, 1, 1], [2, 2, 2], [3, 3, 3], [10, 20, 30], [10, 20, 30]]
        for player in tries { for e in player { t.record(attempt(e)) } }
        #expect(t.playoff != nil)
        #expect(t.currentTurn?.stage == "Playoff")
        t.record(attempt(50))                                   // D
        t.record(attempt(40))                                   // E wins the spot
        #expect(t.seeds?.map { t.players[$0] } == ["A", "B", "C", "E"])
        #expect(t.semifinals.count == 2)
    }

    @Test func survivesSavingAndLoading() throws {
        var t = Tournament(players: ["A", "B", "C", "D"])
        for e in [5, 10, 15, 20, 5] { t.record(attempt(e)) }
        let data = try JSONEncoder().encode(t)
        let loaded = try JSONDecoder().decode(Tournament.self, from: data)
        #expect(loaded == t)
        #expect(loaded.currentTurn == t.currentTurn)
    }
}


@MainActor
struct TournamentStoreTests {

    @Test func redoLastAttemptGivesThePlayerTheirTurnBack() {
        let store = TournamentStore()
        store.start(players: ["A", "B"])
        store.record(GameAttempt(elapsedMs: (T + 10)))
        store.record(GameAttempt(elapsedMs: 2900))            // accidental tap
        #expect(store.tournament?.qualifying[0].count == 2)
        store.undoLastAttempt()
        #expect(store.tournament?.qualifying[0] == [GameAttempt(elapsedMs: (T + 10))])
        #expect(store.tournament?.currentTurn?.detail == "Attempt 2 of 3")
        #expect(store.beforeLastAttempt == nil)              // one step back only
        store.end()
    }
}

struct BestOfTests {
    @Test func dropsTheWorstOnceAllTriesAreIn() {
        #expect(BestOf.counted([90, 100], keep: 2) == [100, 90])        // nothing dropped yet
        #expect(BestOf.counted([90, 60, 100], keep: 2) == [100, 90])
        #expect(BestOf.dropped([90, 60, 100], keep: 2) == [1])
        #expect(BestOf.dropped([90, 100], keep: 2) == [])
        #expect(BestOf.dropped([80, 95, 80, 90], keep: 3) == [2])        // the later of two equal scores
        #expect(BestOf.average([90, 60, 100], keep: 2) == 95)
        #expect(BestOf.average([], keep: 2) == nil)
    }

    @Test func aMatchCountsAllButTheWorst() {
        var m = Match(a: 0, b: 1, attemptsEach: 4)
        for e in [0, 0, 0, 400] { m.record(GameAttempt(elapsedMs: T + e), for: 0) }   // 100 ×3, one awful
        for e in [30, 30, 30, 30] { m.record(GameAttempt(elapsedMs: T + e), for: 1) } // 94 ×4
        #expect(m.aTotalScore == 300)
        #expect(m.bTotalScore == 282)
        #expect(m.winner == 0)
    }
}

struct DuelTests {

    private func attempt(_ errorMs: Int) -> GameAttempt { GameAttempt(elapsedMs: T + errorMs) }

    @Test func playerOneTakesThreeTriesThenPlayerTwo() {
        var duel = Duel()
        var order: [Int] = []
        for _ in 0..<6 {
            order.append(duel.currentTurn!.player)
            duel.record(attempt(20))
        }
        #expect(order == [0, 0, 0, 1, 1, 1])
    }

    @Test func theWorstTryIsDropped() {
        var duel = Duel()
        for e in [0, 0, 400] { duel.record(attempt(e)) }       // 100, 100, (20 dropped)
        for e in [30, 30, 30] { duel.record(attempt(e)) }      // 94, 94, 94
        #expect(duel.averageScore(0) == 100)
        #expect(duel.dropped(0) == [2])
        #expect(duel.winner == 0)
    }

    @Test func higherAverageScoreWins() {
        var duel = Duel()
        for e in [5, 30, -60] { duel.record(attempt(e)) }      // 100, 94, 88
        for e in [15, -40, 80] { duel.record(attempt(e)) }     // 98, 92, 84
        #expect(duel.averageScore(0)! > duel.averageScore(1)!)
        #expect(duel.winner == 0)
        #expect(duel.currentTurn == nil)
    }

    @Test func tieGoesToSuddenDeath() {
        var duel = Duel()
        for _ in 0..<6 { duel.record(attempt(25)) }            // both average 95
        #expect(duel.inSuddenDeath)
        #expect(duel.currentTurn == Duel.Turn(player: 0, detail: "Sudden death"))
        duel.record(attempt(50))                                // P1: 90
        #expect(duel.currentTurn?.player == 1)
        duel.record(attempt(-20))                               // P2: ~97
        #expect(duel.winner == 1)
    }

    @Test func suddenDeathTiedScoreGoesToTheCloserTime() {
        var duel = Duel()
        for _ in 0..<6 { duel.record(attempt(25)) }
        duel.record(attempt(4))                                 // both 100 PERFECT...
        duel.record(attempt(-7))                                // ...but P1 was closer
        #expect(duel.winner == 0)
    }
}

@MainActor
struct ScreenAwakeTests {

    @Test func staysAwakeWhileConnected() async throws {
        var keepAwake: [Bool] = []
        let screen = ScreenAwake(grace: 0.05) { keepAwake.append($0) }
        screen.update(connected: true)
        try await Task.sleep(for: .milliseconds(150))
        #expect(keepAwake == [true])
    }

    @Test func mayLockAfterTheGraceOnceDisconnected() async throws {
        var keepAwake: [Bool] = []
        let screen = ScreenAwake(grace: 0.05) { keepAwake.append($0) }
        screen.update(connected: true)
        screen.update(connected: false)
        #expect(keepAwake.last == true)                       // still on right after the drop
        try await Task.sleep(for: .milliseconds(150))
        #expect(keepAwake.last == false)                      // then the phone may lock
    }

    @Test func reconnectingWithinTheGraceKeepsItAwake() async throws {
        var keepAwake: [Bool] = []
        let screen = ScreenAwake(grace: 0.05) { keepAwake.append($0) }
        screen.update(connected: false)
        screen.update(connected: true)
        try await Task.sleep(for: .milliseconds(150))
        #expect(!keepAwake.contains(false))
    }
}

struct HomeReturnTests {

    @Test func quickSwitchesKeepTheirPlace() {
        #expect(!HomeReturn.shouldGoHome(awayFor: 5))
        #expect(!HomeReturn.shouldGoHome(awayFor: 59))
    }

    @Test func aRealBreakGoesBackHome() {
        #expect(HomeReturn.shouldGoHome(awayFor: 60))
        #expect(HomeReturn.shouldGoHome(awayFor: 3 * 60 * 60))
    }
}

struct CoachStartDrillTests {

    @Test(arguments: Sport.allCases)
    func tagUpIsBetweenTheSplitAndHomeToFirst(sport: Sport) {
        let times = StandardTimes.table(for: sport)
        for category in times.categories {
            for intensity in Intensity.allCases {
                let time = { StandardTimes.time(sport: sport, category: category, drill: $0, intensity: intensity)! }
                let split = time("Home to 2nd") - time("Home to 1st")
                let tagUp = time("Tag up")
                #expect(tagUp < time("Home to 1st"), "\(sport.title) \(category) \(intensity.title)")
                #expect(tagUp > split, "\(sport.title) \(category) \(intensity.title)")
            }
        }
    }

    @Test func coachStartDrillsAreMarked() {
        #expect(StandardTimes.isCoachStart("Tag up"))
        #expect(StandardTimes.isCoachStart("Delivery + Pop (steal 2nd)"))
        #expect(!StandardTimes.isCoachStart("Home to 1st"))
    }

    @Test func softballHasTagUpButNoDeliveryPlusPop() {
        #expect(StandardTimes.softball.drills.contains("Tag up"))
        #expect(!StandardTimes.softball.drills.contains("Delivery + Pop (steal 2nd)"))
        #expect(StandardTimes.baseball.drills.contains("Delivery + Pop (steal 2nd)"))
    }
}

struct GameBreakTargetTests {

    @Test func targetIsRoutineHomeToFirstForTheLevel() {
        #expect(GameBreakTarget(sport: .baseball, category: "High school (60/90)").ms == 4300)
        #expect(GameBreakTarget(sport: .baseball, category: "Frosh (60/90)").ms == 4500)
        #expect(GameBreakTarget(sport: .softball, category: "High school").ms == 3500)
        #expect(GameBreakTarget(sport: .softball, category: "College/elite").ms == 3200)
        #expect(GameBreakTarget(sport: .softball, category: "No such level").ms == nil)
    }

    @Test(arguments: Sport.allCases)
    func everyLevelHasATarget(sport: Sport) {
        for category in StandardTimes.table(for: sport).categories {
            #expect(GameBreakTarget(sport: sport, category: category).ms != nil, "\(sport.title) \(category)")
        }
    }

    @Test func attemptsScoreAgainstTheirOwnTarget() {
        let softball = GameAttempt(elapsedMs: 3473, targetMs: 3500)
        #expect(softball.errorMs == -27)
        #expect(softball.score == 95)
        #expect(GameAttempt(elapsedMs: 4300, targetMs: 4300).isPerfect)
    }

    @Test func attemptsSavedBeforeTargetsWereSelectableUseFourSeconds() throws {
        let old = try JSONDecoder().decode(GameAttempt.self, from: Data(#"{"elapsedMs":4012}"#.utf8))
        #expect(old.targetMs == 4000)
        #expect(old.errorMs == 12)
    }

    @Test func tournamentKeepsTheTargetItStartedWith() throws {
        var t = Tournament(players: ["A", "B"], targetMs: 3500, targetLabel: "Softball · High school")
        t.record(GameAttempt(elapsedMs: 3510, targetMs: t.targetMs))
        let loaded = try JSONDecoder().decode(Tournament.self, from: JSONEncoder().encode(t))
        #expect(loaded.targetMs == 3500)
        #expect(loaded.targetLabel == "Softball · High school")
        // A tournament saved before targets existed reads back as 4.000
        let legacy = try JSONDecoder().decode(Tournament.self, from: Data(#"{"players":["A","B"],"qualifying":[[],[]],"semifinals":[]}"#.utf8))
        #expect(legacy.targetMs == 4000)
    }

    @MainActor
    @Test func shortTargetsKeepRoomAfterTheLockout() {
        let engine = GameBreakEngine()
        engine.targetMs = 3200                                // Softball College/elite
        #expect(engine.lockoutMs == 2500)
        engine.targetMs = 2900
        #expect(engine.lockoutMs == 2200)                     // never closer than 0.7 s to the target
        engine.updateAvailability(connected: true, confirmed: true, failed: false, simulated: false)
        engine.handleTap(GameTap(puckMs: 0, receivedAt: .now))
        engine.handleTap(GameTap(puckMs: 2900, receivedAt: .now))
        #expect(engine.phase == .result(GameAttempt(elapsedMs: 2900, targetMs: 2900)))
    }
}

struct TagUpTriggerTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func onlyTagUpWaitsForTheSecondHit() {
        #expect(TagUpTrigger.applies(to: "Tag up"))
        for drill in StandardTimes.baseball.drills where drill != "Tag up" {
            #expect(!TagUpTrigger.applies(to: drill), "\(drill)")
        }
    }

    @Test func flyBallArmsThenTheCatchStarts() {
        var tagUp = TagUpTrigger()
        let flyBall = tagUp.hit(at: t0)
        #expect(!flyBall)
        #expect(tagUp.isBallInAir(at: t0.addingTimeInterval(3)))
        let atCatch = tagUp.hit(at: t0.addingTimeInterval(4.2))
        #expect(atCatch)                                             // starts the runner
        #expect(!tagUp.isBallInAir(at: t0.addingTimeInterval(4.3)))
        let nextFlyBall = tagUp.hit(at: t0.addingTimeInterval(9))
        #expect(!nextFlyBall)
    }

    @Test func noCatchWithinSixSecondsMeansTheNextHitIsANewFlyBall() {
        var tagUp = TagUpTrigger()
        _ = tagUp.hit(at: t0)
        #expect(tagUp.isBallInAir(at: t0.addingTimeInterval(5.9)))
        #expect(!tagUp.isBallInAir(at: t0.addingTimeInterval(6)))
        let late = tagUp.hit(at: t0.addingTimeInterval(7))
        #expect(!late)                                               // a new fly ball
        let itsCatch = tagUp.hit(at: t0.addingTimeInterval(10))
        #expect(itsCatch)
    }

    @Test func resetForgetsTheFlyBall() {
        var tagUp = TagUpTrigger()
        _ = tagUp.hit(at: t0)
        tagUp.reset()
        let afterReset = tagUp.hit(at: t0.addingTimeInterval(3))
        #expect(!afterReset)
    }
}

struct ProFielderTests {

    @Test func fielderIsSavedAndReadBack() {
        let id = UUID()
        for fielder in [Fielder.team, .position(.shortstop), .player(id)] {
            #expect(Fielder(rawValue: fielder.rawValue) == fielder)
        }
        #expect(Fielder(rawValue: "") == .team)
        #expect(Fielder(rawValue: "position:XX") == .team)
        #expect(Fielder(rawValue: "player:not-a-uuid") == .team)
    }

    private func pending(_ fielder: Fielder, players: [Player]) -> PendingRep {
        PendingRep(fielder: fielder, players: players, sport: .baseball, category: "High school (60/90)",
                   drill: "Home to 1st", intensity: .pressure, runnerTime: 4.2, usedCustomTime: false)
    }

    @Test func playerRepUsesTheirNameAndPosition() {
        let jake = Player(name: "Jake", number: "7", position: .shortstop)
        let rep = pending(.player(jake.id), players: [jake])
        #expect(rep.playerName == "Jake #7")
        #expect(rep.position == .shortstop)
        #expect(Rep(rep, outcome: .out).fielderLabel == "Jake #7 · SS")
    }

    @Test func positionAndTeamReps() {
        #expect(Rep(pending(.position(.center), players: []), outcome: .safe).fielderLabel == "8 · Center field")
        #expect(Rep(pending(.team, players: []), outcome: .safe).fielderLabel == "Team")
    }

    @Test func deletedPlayerCountsForTheTeam() {
        let rep = pending(.player(UUID()), players: [])
        #expect(rep.fielder == .team)
        #expect(rep.playerName.isEmpty)
    }

    @Test func rosterSortsByNumberThenName() {
        let players = [Player(name: "Zed", number: "12"), Player(name: "Amy", number: "3"),
                       Player(name: "Bo"), Player(name: "Al")]
        #expect(players.sorted(by: ProStore.rosterOrder).map(\.name) == ["Amy", "Zed", "Al", "Bo"])
    }
}

struct RepTallyTests {
    @Test func errorsCountAsNotOutButAreKeptApart() {
        let tally = RepTally([.out, .out, .out, .safe, .gloveError, .throwingError, .out, .out])
        #expect(tally.reps == 8)
        #expect(tally.outs == 5)
        #expect(tally.gloveErrors == 1)
        #expect(tally.throwingErrors == 1)
        #expect(tally.outRateText == "63%")
        #expect(RepTally().outRateText == "—")
    }
}

@MainActor
struct ProStoreTests {
    @Test func recordsAndUndoesReps() throws {
        let store = ProStore(inMemory: true)
        let context = try #require(store.container?.mainContext)
        let pending = PendingRep(fielder: .position(.first), players: [], sport: .softball, category: "High school",
                                 drill: "Home to 1st", intensity: .routine, runnerTime: 3.5, usedCustomTime: false)
        let rep = try #require(store.record(pending, outcome: .gloveError))
        var saved = try context.fetch(FetchDescriptor<Rep>())
        #expect(saved.count == 1)
        #expect(saved.first?.outcome == .gloveError)
        #expect(saved.first?.position == .first)
        #expect(saved.first?.intensity == .routine)
        store.delete(rep)
        saved = try context.fetch(FetchDescriptor<Rep>())
        #expect(saved.isEmpty)
    }
}

struct PositionNumberTests {
    @Test func scorebookNumbers() {
        #expect(Position.allCases.map(\.number) == Array(1...9))
        #expect(Position(number: 1) == .pitcher)
        #expect(Position(number: 6) == .shortstop)
        #expect(Position(number: 9) == .right)
        #expect(Position(number: 0) == nil)
        #expect(Position(number: 10) == nil)
        #expect(Position.shortstop.numberedTitle == "6 · Shortstop")
    }
}

struct RepCallTests {
    @Test func uncalledRepIsAnOutEightSecondsAfterTheBuzzer() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(RepCall.outDeadline(start: start, runnerTime: 4.3).timeIntervalSince(start) == 12.3)
    }

    @Test func aLateSafeCanStillFixIt() {
        let logged = Date(timeIntervalSinceReferenceDate: 0)
        #expect(RepCall.canChange(loggedAt: logged, now: logged.addingTimeInterval(10)))
        #expect(!RepCall.canChange(loggedAt: logged, now: logged.addingTimeInterval(16)))
    }

    @MainActor
    @Test func changingALoggedOutToSafe() throws {
        let store = ProStore(inMemory: true)
        let p = PendingRep(fielder: .position(.shortstop), players: [], sport: .baseball, category: "13U (54/80)",
                           drill: "Home to 1st", intensity: .routine, runnerTime: 4.4, usedCustomTime: false)
        let rep = try #require(store.record(p, outcome: .out))
        store.change(rep, to: .safe)
        let saved = try #require(store.container?.mainContext).fetch(FetchDescriptor<Rep>())
        #expect(saved.map(\.outcome) == [.safe])
    }
}

struct VoiceCommandTests {
    private let jake = VoiceCommandParser.RosterName(id: UUID(), name: "Jake")
    private let mia = VoiceCommandParser.RosterName(id: UUID(), name: "Mia Lopez")
    private let jakeB = VoiceCommandParser.RosterName(id: UUID(), name: "Jake Brown")
    private var roster: [VoiceCommandParser.RosterName] { [jake, mia] }

    private func parse(_ text: String, roster: [VoiceCommandParser.RosterName]? = nil) -> VoiceCommand? {
        VoiceCommandParser.parse(text, roster: roster ?? self.roster)
    }

    private func fielder(_ text: String) -> Fielder? { parse(text)?.fielder }

    @Test func numbersOneToNine() {
        let expected: [(String, Position)] = [("1", .pitcher), ("2", .catcher), ("3", .first), ("4", .second),
                                              ("5", .third), ("6", .shortstop), ("7", .left), ("8", .center), ("9", .right)]
        for (said, position) in expected {
            #expect(fielder(said) == .position(position), "\(said)")
        }
        #expect(fielder("Six") == .position(.shortstop))
        #expect(fielder("seven.") == .position(.left))
        #expect(parse("6")?.action == nil)                         // naming the fielder isn't a result
    }

    @Test func numbersTheRecognizerMightMishear() {
        #expect(fielder("to") == .position(.catcher))
        #expect(fielder("Too") == .position(.catcher))
        #expect(fielder("for") == .position(.second))
        #expect(fielder("ate") == .position(.center))
        #expect(fielder("won") == .position(.pitcher))
        #expect(fielder("for safe") == .position(.second))
    }

    @Test func numbersInsideOtherTalkAreIgnored() {
        #expect(parse("go to first") == nil)
        #expect(parse("one more time") == nil)
        #expect(parse("time for water") == nil)
        #expect(parse("nice play short") == nil)
        #expect(parse("good job Jake") == nil)
    }

    @Test func positionWordsAndNames() {
        #expect(fielder("short") == .position(.shortstop))
        #expect(fielder("Shortstop") == .position(.shortstop))
        #expect(fielder("center field") == .position(.center))
        #expect(fielder("second base") == .position(.second))
        #expect(fielder("third") == .position(.third))
        #expect(fielder("first") == .position(.first))
        #expect(fielder("pitcher") == .position(.pitcher))
        #expect(fielder("Jake") == .player(jake.id))
        #expect(fielder("Mia") == .player(mia.id))
        #expect(fielder("Mia Lopez") == .player(mia.id))
    }

    @Test func sharedFirstNamesNeedTheFullName() {
        let both = [jake, jakeB]
        #expect(parse("Jake Brown", roster: both)?.fielder == .player(jakeB.id))
        #expect(parse("Jake", roster: both)?.fielder == .player(jake.id))   // "Jake" is a full name
        #expect(parse("Brown", roster: both) == nil)
    }

    @Test func safe() {
        #expect(parse("Safe") == VoiceCommand(fielder: nil, action: .safe))
        #expect(parse("safe!")?.action == .safe)
        #expect(parse("6 safe") == VoiceCommand(fielder: .position(.shortstop), action: .safe))
        #expect(parse("Jake safe") == VoiceCommand(fielder: .player(jake.id), action: .safe))
    }

    @Test func outIsOptionalButWorks() {
        #expect(parse("out") == VoiceCommand(fielder: nil, action: .out))
        #expect(parse("Out!") == VoiceCommand(fielder: nil, action: .out))
        #expect(parse("6 out") == VoiceCommand(fielder: .position(.shortstop), action: .out))
        #expect(parse("you're out of position") == nil)          // talk
        #expect(parse("get him out") == nil)
    }

    @Test func undo() {
        #expect(parse("Undo") == VoiceCommand(fielder: nil, action: .undo))
        #expect(parse("scratch that")?.action == .undo)
    }

    @Test func everythingElseIsIgnored() {
        #expect(parse("nice play") == nil)
        #expect(parse("you're out of position, let's go again") == nil)
        #expect(parse("let's play it safe out there") == nil)      // too long to be a call
        #expect(parse("") == nil)
    }
}

struct DoublePlayTests {
    @Test func routesFromWhereItsFielded() {
        #expect(DoublePlay.name(from: .third) == "5-4-3")
        #expect(DoublePlay.name(from: .shortstop) == "6-4-3")
        #expect(DoublePlay.name(from: .second) == "4-6-3")
        #expect(DoublePlay.name(from: .first) == "3-6-4")
        #expect(DoublePlay.name(from: .center) == nil)
        #expect(DoublePlay.name(from: .pitcher) == nil)
        #expect(DoublePlay.spoken(from: .shortstop) == "six four three")
    }

    @Test func doublePlaysOnlyFromThreeToSix() {
        #expect(PlayType.doublePlay.allowed(for: .shortstop))
        #expect(!PlayType.doublePlay.allowed(for: .center))
        #expect(!PlayType.doublePlay.allowed(for: nil))
        #expect(PlayType.backhand.allowed(for: .center))
        #expect(PlayType.onTheRun.allowed(for: nil))
    }

    @Test func theOlderSavedDoublePlayReadsAsItsPosition() {
        #expect(Fielder(rawValue: "doublePlay:3B") == .position(.third))
    }
}

struct PlayTypeRepTests {
    private func pending(_ fielder: Fielder, _ type: PlayType, drill: String = "Home to 1st") -> PendingRep {
        PendingRep(fielder: fielder, playType: type, players: [], sport: .baseball, category: "High school (60/90)",
                   drill: drill, intensity: .pressure, runnerTime: 4.2, usedCustomTime: false)
    }

    @Test func doublePlayRepsRecordTheRoute() {
        let p = pending(.position(.shortstop), .doublePlay)
        #expect(p.playType == .doublePlay)
        #expect(p.play == "6-4-3")
        let rep = Rep(p, outcome: .safe)
        #expect(rep.playType == .doublePlay)
        #expect(rep.fielderLabel == "6-4-3 double play")
    }

    @Test func backhandAndOnTheRun() {
        let rep = Rep(pending(.position(.shortstop), .backhand), outcome: .out)
        #expect(rep.playType == .backhand)
        #expect(rep.play.isEmpty)
        #expect(rep.fielderLabel == "6 · Shortstop · Backhand")
        #expect(Rep(pending(.position(.third), .onTheRun), outcome: .out).fielderLabel == "5 · 3rd base · On the run")
    }

    @Test func playTypesOnlyCountInHomeToFirst() {
        #expect(pending(.position(.shortstop), .backhand, drill: "Tag up").playType == .standard)
        #expect(pending(.position(.shortstop), .doublePlay, drill: "Home to 2nd").play.isEmpty)
    }

    @Test func noDoublePlayFromTheOutfield() {
        #expect(pending(.position(.center), .doublePlay).playType == .standard)
    }

    @Test func repsFromBeforePlayTypes() {
        let rep = Rep(pending(.position(.shortstop), .standard), outcome: .out)
        rep.playTypeRaw = ""
        #expect(rep.playType == .standard)
        rep.play = "6-4-3"
        #expect(rep.playType == .doublePlay)                    // logged by the double play build
    }
}

struct DayReportTests {
    private func rep(_ position: Position?, _ type: PlayType, _ outcome: RepOutcome) -> Rep {
        Rep(PendingRep(fielder: position.map(Fielder.position) ?? .team, playType: type, players: [],
                       sport: .baseball, category: "13U (54/80)", drill: "Home to 1st", intensity: .routine,
                       runnerTime: 4.4, usedCustomTime: false), outcome: outcome)
    }

    @Test func gropTheScorebookWay() {
        #expect(RepTally([.out, .out, .out, .out, .out, .safe]).rateText == ".833")
        #expect(RepTally([.out, .out]).rateText == "1.000")
        #expect(RepTally([.safe]).rateText == ".000")
        #expect(RepTally([.out, .gloveError]).rateText == ".500")   // old errors count as safe
        #expect(RepTally().rateText == "—")
    }

    @Test func byPositionInScorebookOrder() {
        let reps = [rep(.shortstop, .standard, .out), rep(.second, .backhand, .safe),
                    rep(.shortstop, .backhand, .safe), rep(nil, .standard, .out), rep(.shortstop, .onTheRun, .out)]
        let rows = RepBreakdown.byPosition(reps)
        #expect(rows.map(\.title) == ["4 · 2nd base", "6 · Shortstop", "Whole team"])
        #expect(rows[1].tally.reps == 3)
        #expect(rows[1].tally.rateText == ".667")
    }

    @Test func byPlayTypeWithDoublePlayRoutes() {
        let reps = [rep(.shortstop, .standard, .out), rep(.shortstop, .backhand, .safe),
                    rep(.second, .backhand, .out), rep(.third, .onTheRun, .out),
                    rep(.shortstop, .doublePlay, .out), rep(.third, .doublePlay, .safe), rep(.shortstop, .doublePlay, .out)]
        let rows = RepBreakdown.byPlayType(reps)
        #expect(rows.map(\.title) == ["Straight up", "On the run", "Backhand", "Double play", "5-4-3", "6-4-3"])
        #expect(rows.map(\.isDetail) == [false, false, false, false, true, true])
        #expect(rows[2].tally.rateText == ".500")
        #expect(rows[3].tally.reps == 3)
        #expect(rows[5].tally.rateText == "1.000")
    }
}

struct VoicePlayAndPauseTests {
    private func parse(_ text: String) -> VoiceCommand? { VoiceCommandParser.parse(text) }

    private func call(_ position: Position?, _ type: PlayType?, _ action: VoiceCommand.Action? = nil) -> VoiceCommand {
        VoiceCommand(fielder: position.map(Fielder.position), action: action, playType: type)
    }

    @Test func doublePlayWithWhereItsFielded() {
        #expect(parse("turn two five") == call(.third, .doublePlay))
        #expect(parse("Turn two, third") == call(.third, .doublePlay))
        #expect(parse("turn 2 6") == call(.shortstop, .doublePlay))
        #expect(parse("turn it short") == call(.shortstop, .doublePlay))
        #expect(parse("turning two, 6") == call(.shortstop, .doublePlay))
        #expect(parse("5 turning two") == call(.third, .doublePlay))
        #expect(parse("turn two 4") == call(.second, .doublePlay))
        #expect(parse("turn two three") == call(.first, .doublePlay))
        #expect(parse("six turn two") == call(.shortstop, .doublePlay))
        #expect(parse("double play short") == call(.shortstop, .doublePlay))
        #expect(parse("roll it 5") == call(.third, .doublePlay))
        #expect(parse("let's get two, short") == call(.shortstop, .doublePlay))
    }

    @Test func doublePlayAlone() {
        for said in ["Turn two", "roll it", "Double play", "let's get two", "get two", "turn to",
                     "turning two", "Turning 2", "turning to", "turnin' two", "we're turning two"] {
            #expect(parse(said) == call(nil, .doublePlay), "\(said)")
        }
    }

    @Test func backhand() {
        #expect(parse("backhand") == call(nil, .backhand))
        #expect(parse("Make it a backhand") == call(nil, .backhand))
        #expect(parse("make it a back hand") == call(nil, .backhand))
        #expect(parse("6 backhand") == call(.shortstop, .backhand))
        #expect(parse("backhand, short") == call(.shortstop, .backhand))
        #expect(parse("make it a backhand 4") == call(.second, .backhand))
    }

    @Test func straightUp() {
        #expect(parse("straight up") == call(nil, .standard))
        #expect(parse("6 straight up") == call(.shortstop, .standard))
        #expect(PlayType.standard.title == "Straight up")
    }

    @Test func onTheRun() {
        #expect(parse("On the run") == call(nil, .onTheRun))
        #expect(parse("5 on the run") == call(.third, .onTheRun))
        #expect(parse("on the run, third") == call(.third, .onTheRun))
    }

    @Test func noDoublePlayFromTheOutfield() {
        #expect(parse("turn two 8") == nil)
        #expect(parse("turn two pitcher") == nil)
        #expect(parse("8 backhand") == call(.center, .backhand))
    }

    @Test func playWithSafe() {
        #expect(parse("turn two short safe") == call(.shortstop, .doublePlay, .safe))
        #expect(parse("backhand safe") == call(nil, .backhand, .safe))
    }

    @Test func talkIsStillIgnored() {
        #expect(parse("let's get two more reps") == nil)
        #expect(parse("work on your backhand") == nil)
        #expect(parse("you're on the run too much") == nil)
        #expect(parse("turn two quick") == nil)
    }

    @Test func ghostRunnerPauseAndResume() {
        #expect(parse("Ghost Runner pause")?.action == .pause)
        #expect(parse("ghostrunner, pause.")?.action == .pause)
        #expect(parse("Ghost Runner resume")?.action == .resume)
        #expect(parse("GhostRunner resume")?.action == .resume)
        #expect(parse("pause") == nil)
        #expect(parse("resume") == nil)
        #expect(parse("ghost runner") == nil)
    }
}

struct CallChangeTests {
    private let ss = Fielder.position(.shortstop)
    private let third = Fielder.position(.third)
    private let center = Fielder.position(.center)

    @Test func thePlayCarriesToTheNewFielder() {
        // "make it a backhand" at third, then "6": still a backhand
        let r = CallChange.apply(fielder: ss, playType: nil, to: (third, .backhand))
        #expect(r.fielder == ss)
        #expect(r.playType == .backhand)
        #expect(CallChange.apply(fielder: third, playType: nil, to: (ss, .onTheRun)).playType == .onTheRun)
        #expect(CallChange.apply(fielder: third, playType: nil, to: (ss, .doublePlay)).playType == .doublePlay)
    }

    @Test func aNewPlayKeepsTheFielder() {
        let r = CallChange.apply(fielder: nil, playType: .onTheRun, to: (ss, .backhand))
        #expect(r == (ss, .onTheRun))
        #expect(CallChange.apply(fielder: nil, playType: .standard, to: (ss, .backhand)).playType == .standard)
    }

    @Test func aDoublePlayDoesntFollowToTheOutfield() {
        #expect(CallChange.apply(fielder: center, playType: nil, to: (ss, .doublePlay)) == (center, .standard))
    }

    @Test func turnTwoWithAnOutfielderUpWaits() {
        #expect(CallChange.apply(fielder: nil, playType: .doublePlay, to: (center, .backhand)) == (center, .backhand))
    }
}

struct ErrorAndDrillVoiceTests {
    private func parse(_ text: String) -> VoiceCommand? { VoiceCommandParser.parse(text) }

    @Test func error() {
        #expect(parse("error") == VoiceCommand(fielder: nil, action: .error))
        #expect(parse("Error!") == VoiceCommand(fielder: nil, action: .error))
        #expect(parse("6 error") == VoiceCommand(fielder: .position(.shortstop), action: .error))
        #expect(parse("throwing error") == VoiceCommand(fielder: nil, action: .error))
        #expect(parse("glove error short") == VoiceCommand(fielder: .position(.shortstop), action: .error))
        #expect(parse("that's an error on you") == nil)
    }

    @Test func errorsCountAgainstGROPButAreKept() {
        let tally = RepTally([.out, .out, .out, .error, .safe])
        #expect(tally.rateText == ".600")
        #expect(tally.errors == 1)
        #expect(RepTally([.gloveError, .throwingError]).errors == 2)     // older test builds
        #expect(RepOutcome.error.isError)
        #expect(!RepOutcome.safe.isError)
    }

    @Test func drillsByName() {
        let expected: [(String, String)] = [
            ("home to first", "Home to 1st"), ("Home to 1st", "Home to 1st"), ("home 2 first", "Home to 1st"),
            ("home to second", "Home to 2nd"), ("home to third", "Home to 3rd"),
            ("second to home", "2nd to Home"), ("3rd to home", "3rd to Home"),
            ("tag up", "Tag up"), ("Tag-up", "Tag up"),
            ("delivery and pop", "Delivery + Pop (steal 2nd)"), ("delivery plus pop", "Delivery + Pop (steal 2nd)"),
            ("steal second", "Delivery + Pop (steal 2nd)"), ("drill tag up", "Tag up"),
        ]
        for (said, drill) in expected {
            #expect(parse(said) == VoiceCommand(fielder: nil, action: nil, drill: drill), "\(said)")
        }
    }

    @Test func drillWithAFielderOrPlay() {
        #expect(parse("tag up 8") == VoiceCommand(fielder: .position(.center), action: nil, drill: "Tag up"))
        #expect(parse("home to first backhand") ==
                VoiceCommand(fielder: nil, action: nil, playType: .backhand, drill: "Home to 1st"))
        #expect(parse("home to second") != VoiceCommand(fielder: .position(.second), action: nil))
    }

    @Test func drillTalkIsIgnored() {
        #expect(parse("let's do tag up next") == nil)
        #expect(parse("run home to first") == nil)
    }

    @Test func spokenDrillNames() {
        #expect(ContentView.spokenDrill("Home to 1st") == "Home to first")
        #expect(ContentView.spokenDrill("Delivery + Pop (steal 2nd)") == "Delivery and Pop")
        #expect(ContentView.spokenDrill("2nd to Home") == "second to Home")
    }
}

struct MoreNaturalCallTests {
    private func parse(_ text: String) -> VoiceCommand? { VoiceCommandParser.parse(text) }

    @Test func leadInsBeforeACall() {
        #expect(parse("Let's make it a backhand") == VoiceCommand(fielder: nil, action: nil, playType: .backhand))
        #expect(parse("let's make it a backhand, 6") ==
                VoiceCommand(fielder: .position(.shortstop), action: nil, playType: .backhand))
        #expect(parse("okay, on the run") == VoiceCommand(fielder: nil, action: nil, playType: .onTheRun))
        #expect(parse("make it a double play") == VoiceCommand(fielder: nil, action: nil, playType: .doublePlay))
        #expect(parse("now 5") == VoiceCommand(fielder: .position(.third), action: nil))
        #expect(parse("let's get two") == VoiceCommand(fielder: nil, action: nil, playType: .doublePlay))
        #expect(parse("all right let's do it again") == nil)          // still just talk
        #expect(parse("let's go") == nil)
    }

    @Test func stealingDrillNames() {
        for said in ["coming down", "Stealing second", "steal second", "pop and delivery", "delivery plus pop"] {
            #expect(parse(said)?.drill == "Delivery + Pop (steal 2nd)", "\(said)")
        }
    }

    @Test func getEmAtHome() {
        for said in ["get em at home", "Get 'em at home", "get him at home", "let's get 'em at home",
                     "going four", "Going 4", "going for", "goin' four", "okay, going four"] {
            #expect(parse(said)?.drill == "3rd to Home", "\(said)")
        }
    }

    @Test func turnTwoFromFirstIsThreeSixFour() {
        #expect(parse("turn two 3")?.fielder == .position(.first))
        #expect(DoublePlay.spoken(from: .first) == "three six four")
    }
}

struct StealingReportTests {
    private func rep(_ drill: String, _ outcome: RepOutcome, play: String = "") -> Rep {
        let r = Rep(PendingRep(fielder: .position(.catcher), players: [], sport: .baseball, category: "13U (54/80)",
                               drill: drill, intensity: .routine, runnerTime: 3.2, usedCustomTime: false), outcome: outcome)
        if !play.isEmpty { r.play = play; r.playTypeRaw = PlayType.doublePlay.rawValue }
        return r
    }

    @Test func caughtStealing() {
        let reps = [rep("Delivery + Pop (steal 2nd)", .out), rep("Delivery + Pop (steal 2nd)", .safe),
                    rep("Delivery + Pop (steal 2nd)", .out), rep("Home to 1st", .safe)]
        let steals = RepBreakdown.caughtStealing(reps)
        #expect(steals?.reps == 3)
        #expect(steals?.rateText == ".667")
        #expect(RepBreakdown.caughtStealing([rep("Home to 1st", .out)]) == nil)
    }

    @Test func byDrillInDrillListOrder() {
        let reps = [rep("Delivery + Pop (steal 2nd)", .out), rep("Tag up", .safe), rep("Home to 1st", .out)]
        #expect(RepBreakdown.byDrill(reps).map(\.title) == ["Home to 1st", "Tag up", "Caught stealing"])
    }

    @Test func olderThreeSixThreeRepsStillShow() {
        let reps = [rep("Home to 1st", .out, play: "3-6-3"), rep("Home to 1st", .out, play: "6-4-3")]
        #expect(RepBreakdown.byPlayType(reps).map(\.title) == ["Double play", "6-4-3", "3-6-3"])
    }
}

struct FillerWordTests {
    private func parse(_ text: String) -> VoiceCommand? { VoiceCommandParser.parse(text) }
    private func call(_ position: Position?, _ type: PlayType? = nil, _ action: VoiceCommand.Action? = nil) -> VoiceCommand {
        VoiceCommand(fielder: position.map(Fielder.position), action: action, playType: type)
    }

    @Test func howSessionsStart() {
        #expect(parse("Okay, here we go, straight up third") == call(.third, .standard))
        #expect(parse("okay here we go straight up third base") == call(.third, .standard))
        #expect(parse("Here we go again, second base") == call(.second))
        #expect(parse("all right, here we go, short") == call(.shortstop))
        #expect(parse("let's go, shortstop") == call(.shortstop))
    }

    @Test func somethingThenThePosition() {
        #expect(parse("backhand at short") == call(.shortstop, .backhand))
        #expect(parse("straight up, first") == call(.first, .standard))
        #expect(parse("on the run at third") == call(.third, .onTheRun))
        #expect(parse("let's make it a backhand, then second") == call(.second, .backhand))
        #expect(parse("okay safe") == call(nil, nil, .safe))
        #expect(parse("okay ghost runner pause")?.action == .pause)
    }

    @Test func fillerAloneIsNothing() {
        #expect(parse("here we go") == nil)
        #expect(parse("okay, let's go again") == nil)
    }

    @Test func talkWithRealWordsIsStillIgnored() {
        #expect(parse("nice play at short") == nil)
        #expect(parse("here we go, stay low on this one") == nil)
        #expect(parse("make it a good throw") == nil)
        #expect(parse("you're out of position, let's go again") == nil)
    }
}

struct GROPCountsTests {
    private func rep(_ drill: String, _ type: PlayType, _ outcome: RepOutcome, _ position: Position = .shortstop) -> Rep {
        Rep(PendingRep(fielder: .position(position), playType: type, players: [], sport: .baseball,
                       category: "High school (60/90)", drill: drill, intensity: .routine, runnerTime: 4.3,
                       usedCustomTime: false), outcome: outcome)
    }

    @Test func onlyHomeToFirstNonDoublePlaysCount() {
        #expect(RepBreakdown.countsForGROP(rep("Home to 1st", .standard, .out)))
        #expect(RepBreakdown.countsForGROP(rep("Home to 1st", .backhand, .safe)))
        #expect(RepBreakdown.countsForGROP(rep("Home to 1st", .onTheRun, .error)))
        #expect(!RepBreakdown.countsForGROP(rep("Home to 1st", .doublePlay, .safe)))
        #expect(!RepBreakdown.countsForGROP(rep("Delivery + Pop (steal 2nd)", .standard, .safe, .catcher)))
        #expect(!RepBreakdown.countsForGROP(rep("Tag up", .standard, .safe, .center)))
        #expect(!RepBreakdown.countsForGROP(rep("3rd to Home", .standard, .safe, .left)))
    }

    @Test func gropLeavesTheOthersOut() {
        let reps = [rep("Home to 1st", .standard, .out), rep("Home to 1st", .backhand, .out),
                    rep("Home to 1st", .standard, .safe), rep("Home to 1st", .doublePlay, .safe),
                    rep("Tag up", .standard, .safe, .center), rep("Delivery + Pop (steal 2nd)", .standard, .safe, .catcher)]
        let grop = RepBreakdown.gropTally(reps)
        #expect(grop.reps == 3)
        #expect(grop.rateText == ".667")
        #expect(RepBreakdown.doublePlays(reps)?.reps == 1)
        #expect(RepBreakdown.caughtStealing(reps)?.reps == 1)
        // Positions show GROP: the center fielder's tag up and the catcher's throw aren't in it
        #expect(RepBreakdown.byPosition(reps).map(\.title) == ["6 · Shortstop"])
        // Every rep still shows by drill and by play type
        #expect(RepBreakdown.byDrill(reps).map(\.tally.reps).reduce(0, +) == 6)
        #expect(RepBreakdown.byPlayType(reps).filter { !$0.isDetail }.map(\.tally.reps).reduce(0, +) == 6)
    }
}

struct TeamLevelTests {
    private func rep(_ sport: Sport, _ category: String, _ outcome: RepOutcome, daysAgo: Int) -> Rep {
        Rep(PendingRep(fielder: .position(.shortstop), players: [], sport: sport, category: category,
                       drill: "Home to 1st", intensity: .routine, runnerTime: 4.3, usedCustomTime: false),
            outcome: outcome, at: Date().addingTimeInterval(Double(-daysAgo * 86_400)))
    }

    @Test func eachLevelKeepsItsOwnStats() {
        let reps = [rep(.baseball, "13U (54/80)", .out, daysAgo: 0), rep(.baseball, "13U (54/80)", .safe, daysAgo: 0),
                    rep(.baseball, "High school (60/90)", .out, daysAgo: 0), rep(.baseball, "High school (60/90)", .out, daysAgo: 3),
                    rep(.softball, "High school", .safe, daysAgo: 5)]
        let levels = RepBreakdown.levels(reps)
        #expect(levels.count == 3)
        let thirteen = levels.first { $0.level.category == "13U (54/80)" }
        #expect(thirteen?.byIntensity.first?.grop.rateText == ".500")
        let high = levels.first { $0.level.category == "High school (60/90)" }
        #expect(high?.byIntensity.first?.grop.rateText == "1.000")
        #expect(high?.reps == 2)
        #expect(levels.last?.level.title == "Softball · High school")        // practiced longest ago
    }

    @Test func sameCategoryNameInBothSportsStaysApart() {
        let reps = [rep(.baseball, "High school", .out, daysAgo: 0), rep(.softball, "High school", .safe, daysAgo: 0)]
        #expect(RepBreakdown.levels(reps).count == 2)
    }

    @Test func daysWithinALevel() {
        let reps = [rep(.baseball, "13U (54/80)", .out, daysAgo: 0), rep(.baseball, "13U (54/80)", .safe, daysAgo: 1),
                    rep(.baseball, "13U (54/80)", .out, daysAgo: 1)]
        let days = RepBreakdown.days(reps)
        #expect(days.map(\.reps) == [1, 2])
        #expect(days[1].grop.rateText == ".500")
    }

    @Test func levelTitles() {
        #expect(TeamLevel(sportRaw: "baseball", category: "13U (54/80)").title == "Baseball · 13U (54/80)")
        #expect(TeamLevel(sportRaw: "softball", category: "").title == "Softball")
    }
}

struct SkipCallTests {
    private func parse(_ text: String) -> VoiceCommand? { VoiceCommandParser.parse(text) }

    @Test func skipCalls() {
        for said in ["skip", "Skip it", "skip that", "bad hop", "Bad fungo", "no rep", "do over", "okay, skip",
                     "bad hop, skip", "let's do it over"] {
            #expect(parse(said) == VoiceCommand(fielder: nil, action: .skip), "\(said)")
        }
    }

    @Test func talkAboutHopsIsIgnored() {
        #expect(parse("that was a bad hop for him") == nil)
        #expect(parse("don't skip the drill") == nil)
    }
}

@MainActor
struct VoiceLogTests {
    @Test func keepsTheLatestFifty() {
        let log = VoiceLog()
        for i in 0..<60 { log.add(heard: "call \(i)", understoodAs: i % 2 == 0 ? "call \(i)" : nil) }
        #expect(log.entries.count == 50)
        #expect(log.entries.first?.heard == "call 59")         // newest first
        #expect(log.entries.first?.understoodAs == nil)
        log.clear()
        #expect(log.entries.isEmpty)
    }
}

struct TeamProgressTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func rep(_ daysAgo: Int, _ outcome: RepOutcome, _ position: Position = .shortstop,
                     type: PlayType = .standard, drill: String = "Home to 1st") -> Rep {
        Rep(PendingRep(fielder: .position(position), playType: type, players: [], sport: .baseball,
                       category: "13U (54/80)", drill: drill, intensity: .routine, runnerTime: 4.4,
                       usedCustomTime: false),
            outcome: outcome, at: now.addingTimeInterval(Double(-daysAgo * 86_400)))
    }

    @Test func trendIsOnePointPerPracticeOldestFirst() {
        let reps = [rep(0, .out), rep(0, .safe), rep(3, .out), rep(3, .out),
                    rep(5, .out, type: .doublePlay)]                       // only a double play that day
        let points = TeamProgress.trend(reps, calendar: calendar)
        #expect(points.map(\.grop.reps) == [2, 2])
        #expect(points.map(\.rate) == [1.0, 0.5])
    }

    @Test func rangesCountBackFromToday() {
        let reps = [rep(0, .out), rep(29, .out), rep(30, .safe), rep(89, .out), rep(120, .safe)]
        #expect(TeamProgress.inRange(reps, .days30, now: now, calendar: calendar).count == 2)
        #expect(TeamProgress.inRange(reps, .days90, now: now, calendar: calendar).count == 4)
        #expect(TeamProgress.inRange(reps, .all, now: now, calendar: calendar).count == 5)
    }

    @Test func changeAgainstThePeriodBefore() throws {
        // Last 30 days: 3 of 4; the 30 days before: 1 of 2
        let reps = [rep(1, .out), rep(2, .out), rep(3, .out), rep(4, .safe), rep(40, .out), rep(45, .safe)]
        let change = try #require(TeamProgress.change(reps, range: .days30, now: now, calendar: calendar))
        #expect(change.from == 0.5)
        #expect(change.to == 0.75)
        #expect(TeamProgress.deltaText(change.delta) == "+.250")
        #expect(change.comparedWith == "vs the 30 days before")
        #expect(TeamProgress.change([rep(1, .out)], range: .days30, now: now, calendar: calendar) == nil)
    }

    @Test func changeOverAllIsFirstPracticeToLatest() throws {
        let reps = [rep(60, .safe), rep(60, .out), rep(10, .out), rep(0, .out), rep(0, .out)]
        let change = try #require(TeamProgress.change(reps, range: .all, now: now, calendar: calendar))
        #expect(change.from == 0.5)
        #expect(change.to == 1.0)
    }

    @Test func comparingTwoPractices() {
        let before = [rep(7, .out, .shortstop), rep(7, .safe, .shortstop), rep(7, .safe, .second)]
        let after = [rep(0, .out, .shortstop), rep(0, .out, .shortstop), rep(0, .out, .third)]
        let rows = TeamProgress.compare(before: before, after: after, by: .position)
        #expect(rows.map(\.title) == ["5 · 3rd base", "6 · Shortstop", "4 · 2nd base"])
        let short = rows[1]
        #expect(short.before?.rateText == ".500")
        #expect(short.after?.rateText == "1.000")
        #expect(short.delta == 0.5)
        #expect(rows[0].before == nil)                                  // third only played in the later practice
        #expect(rows[2].after == nil)
    }

    @Test func comparingByPlayType() {
        let before = [rep(7, .safe, type: .backhand), rep(7, .out, type: .doublePlay)]
        let after = [rep(0, .out, type: .backhand), rep(0, .out, type: .onTheRun)]
        let rows = TeamProgress.compare(before: before, after: after, by: .playType)
        #expect(rows.map(\.title) == ["On the run", "Backhand", "Double play"])
        #expect(rows[1].delta == 1.0)
    }

    @Test func deltaText() {
        #expect(TeamProgress.deltaText(0.0833) == "+.083")
        #expect(TeamProgress.deltaText(-0.042) == "\u{2212}.042")
        #expect(TeamProgress.deltaText(0) == "±.000")
        #expect(RepTally.rateText(1) == "1.000")
        #expect(RepTally.rateText(0.5) == ".500")
    }
}

struct IntensityCallTests {
    private func parse(_ text: String) -> VoiceCommand? { VoiceCommandParser.parse(text) }

    @Test func theThreeIntensities() {
        #expect(parse("routine")?.intensity == .routine)
        #expect(parse("Pressure")?.intensity == .pressure)
        #expect(parse("hair on fire")?.intensity == .hairOnFire)
        #expect(parse("Hair on fire!")?.intensity == .hairOnFire)
        #expect(parse("okay, hair on fire")?.intensity == .hairOnFire)
        #expect(parse("let's go pressure")?.intensity == .pressure)
    }

    @Test func howTheRecognizerMightWriteHairOnFire() {
        for said in ["hairs on fire", "here on fire", "air on fire", "hair's on fire"] {
            #expect(parse(said)?.intensity == .hairOnFire, "\(said)")
        }
    }

    @Test func withOtherCalls() {
        let call = parse("pressure, short")
        #expect(call?.intensity == .pressure)
        #expect(call?.fielder == .position(.shortstop))
        #expect(parse("hair on fire backhand 6")?.playType == .backhand)
        #expect(parse("home to first routine")?.drill == "Home to 1st")
        #expect(parse("home to first routine")?.intensity == .routine)
    }

    @Test func talkAboutPressureIsIgnored() {
        #expect(parse("no pressure guys") == nil)
        #expect(parse("make the routine play") == nil)
        #expect(parse("we're on fire today") == nil)
    }
}

struct DrillFieldingTests {
    @Test func outfieldDrills() {
        for drill in ["Home to 2nd", "Home to 3rd", "2nd to Home", "Tag up"] {
            #expect(DrillFielding.kind(for: drill) == .outfield, "\(drill)")
        }
        #expect(DrillFielding.kind(for: "Home to 1st") == .called)
        #expect(DrillFielding.kind(for: "3rd to Home") == .called)
        #expect(DrillFielding.kind(for: "Delivery + Pop (steal 2nd)") == .stealing)
    }

    @Test func outfieldRepsSayOutfield() {
        #expect(Fielder(rawValue: Fielder.outfield.rawValue) == .outfield)
        #expect(Fielder.outfield.title == "Outfield")
        let p = PendingRep(fielder: .outfield, players: [], sport: .baseball, category: "13U (54/80)",
                           drill: "Tag up", intensity: .routine, runnerTime: 3.8, usedCustomTime: false)
        #expect(p.position == nil)
        #expect(p.positionCode == "OF")
        let rep = Rep(p, outcome: .safe)
        #expect(rep.fielderLabel == "Outfield")
        #expect(!RepBreakdown.countsForGROP(rep))
    }
}

struct IntensityBucketTests {
    private func rep(_ intensity: Intensity, _ outcome: RepOutcome, custom: Bool = false) -> Rep {
        Rep(PendingRep(fielder: .position(.shortstop), players: [], sport: .baseball, category: "13U (54/80)",
                       drill: "Home to 1st", intensity: intensity, runnerTime: 4.4, usedCustomTime: custom),
            outcome: outcome)
    }

    @Test func eachIntensityHasItsOwnGROP() {
        let reps = [rep(.routine, .out), rep(.routine, .out), rep(.routine, .out), rep(.routine, .safe),
                    rep(.hairOnFire, .safe), rep(.hairOnFire, .safe), rep(.hairOnFire, .out),
                    rep(.pressure, .out, custom: true)]
        let rows = RepBreakdown.gropByIntensity(reps)
        #expect(rows.map(\.bucket) == [.routine, .hairOnFire, .custom])
        #expect(rows[0].grop.rateText == ".750")                 // Hair on fire doesn't pull Routine down
        #expect(rows[1].grop.rateText == ".333")
        #expect(rows[2].grop.reps == 1)                          // a custom time is its own bucket
        #expect(RepBreakdown.buckets(reps) == [.routine, .hairOnFire, .custom])
    }

    @Test func bucketFollowsTheIntensityButton() {
        #expect(rep(.pressure, .out).bucket == .pressure)
        #expect(rep(.pressure, .out, custom: true).bucket == .custom)
    }
}

@MainActor
struct PlayerProfileTests {
    private func pending(_ profile: UUID?, _ category: String = "13U (54/80)") -> PendingRep {
        PendingRep(fielder: .position(.shortstop), profileID: profile, players: [], sport: .baseball,
                   category: category, drill: "Home to 1st", intensity: .routine, runnerTime: 4.4,
                   usedCustomTime: false)
    }

    @Test func privateTrainingStaysOutOfTeamStats() throws {
        let store = ProStore(inMemory: true)
        let context = try #require(store.container?.mainContext)
        let jake = Player(name: "Jake")
        context.insert(jake)
        store.record(pending(nil), outcome: .out)
        store.record(pending(nil), outcome: .safe)
        store.record(pending(jake.id), outcome: .out)
        store.record(pending(jake.id, "High school (60/90)"), outcome: .out)

        let level = TeamLevel(sportRaw: "baseball", category: "13U (54/80)")
        let team = try context.fetch(FetchDescriptor<Rep>(predicate: RepScope.team(level).filter))
        #expect(team.count == 2)                                   // Jake's rep at 13U isn't the team's
        let player = try context.fetch(FetchDescriptor<Rep>(predicate: RepScope.player(id: jake.id, name: "Jake").filter))
        #expect(player.count == 2)                                 // across levels
        #expect(player.allSatisfy { $0.profileID == jake.id })
    }

    @Test func profileCarriesWhenCrediting() {
        let id = UUID()
        let credited = pending(id).crediting(.position(.third), playType: .backhand, players: [])
        #expect(credited.profileID == id)
    }

    @Test func scopeTitles() {
        #expect(RepScope.player(id: UUID(), name: "Jake").title == "Jake")
        #expect(RepScope.player(id: UUID(), name: "Jake").gropLabel == "GHOST OUT PERCENTAGE")
        #expect(RepScope.team(TeamLevel(sportRaw: "baseball", category: "13U (54/80)")).gropLabel == "GHOST OUT PERCENTAGE")
    }
}

struct OneHandTests {
    private func parse(_ text: String) -> VoiceCommand? { VoiceCommandParser.parse(text) }

    @Test func oneHandCalls() {
        for said in ["one hand", "One handed", "one hander", "make it a one hander", "let's make it a one hander",
                     "1 handed", "won hand"] {
            #expect(parse(said)?.playType == .oneHand, "\(said)")
        }
        #expect(parse("one hand, short")?.fielder == .position(.shortstop))
        #expect(parse("one hand")?.fielder == nil)                // not the pitcher
        #expect(PlayType.oneHand.title == "One hand")
        #expect(PlayType.oneHand.allowed(for: .center))
    }
}

@MainActor
struct NamedTeamTests {
    private func pending(team: UUID? = nil, profile: UUID? = nil, _ category: String = "12U") -> PendingRep {
        PendingRep(fielder: .position(.shortstop), profileID: profile, teamID: team, players: [], sport: .baseball,
                   category: category, drill: "Home to 1st", intensity: .routine, runnerTime: 4.3,
                   usedCustomTime: false)
    }

    @Test func twoTeamsAtTheSameLevelStayApart() throws {
        let store = ProStore(inMemory: true)
        let context = try #require(store.container?.mainContext)
        let storm = Team(name: "Storm 12U", sport: .baseball, category: "11U–12U (50/70)")
        let tigers = Team(name: "Tigers 12U", sport: .baseball, category: "11U–12U (50/70)")
        context.insert(storm)
        context.insert(tigers)
        store.record(pending(team: storm.id), outcome: .out)
        store.record(pending(team: storm.id), outcome: .out)
        store.record(pending(team: tigers.id), outcome: .safe)
        let stormReps = try context.fetch(FetchDescriptor<Rep>(predicate: RepScope.namedTeam(id: storm.id, name: "Storm 12U").filter))
        let tigerReps = try context.fetch(FetchDescriptor<Rep>(predicate: RepScope.namedTeam(id: tigers.id, name: "Tigers 12U").filter))
        #expect(stormReps.count == 2)
        #expect(tigerReps.count == 1)
    }

    @Test func namingALevelKeepsItsHistory() throws {
        let store = ProStore(inMemory: true)
        let context = try #require(store.container?.mainContext)
        let level = TeamLevel(sportRaw: "baseball", category: "13U (54/80)")
        store.record(pending(profile: nil, "13U (54/80)"), outcome: .out)
        store.record(pending(profile: nil, "13U (54/80)"), outcome: .safe)
        store.record(pending(profile: UUID(), "13U (54/80)"), outcome: .out)        // a player's, stays theirs
        let team = try #require(store.name(level, as: "Storm 13U"))
        let named = try context.fetch(FetchDescriptor<Rep>(predicate: RepScope.namedTeam(id: team.id, name: team.name).filter))
        #expect(named.count == 2)
        #expect(try context.fetch(FetchDescriptor<Rep>(predicate: RepScope.team(level).filter)).isEmpty)
        #expect(store.teams().map(\.name) == ["Storm 13U"])
    }

    @Test func aRepIsForATeamOrAPlayerNotBoth() {
        let p = pending(team: UUID(), profile: UUID())
        #expect(p.teamID == nil)
        #expect(p.profileID != nil)
        #expect(Rep(pending(team: UUID()), outcome: .out).teamKey.isEmpty == false)
    }

    @Test func titles() {
        let scope = RepScope.namedTeam(id: UUID(), name: "Storm 12U")
        #expect(scope.title == "Storm 12U")
        #expect(scope.gropLabel == "GHOST OUT PERCENTAGE")
    }
}

struct PlayerLevelTests {
    @Test func playersCarryALevel() {
        let jake = Player(name: "Jake", sport: .softball, category: "13U–14U")
        #expect(jake.sport == .softball)
        #expect(jake.levelTitle == "Softball · 13U–14U")
        #expect(Player(name: "Old").levelTitle == nil)            // added before levels
    }
}

struct LevelGuessTests {
    @Test func agesInTheName() {
        #expect(LevelGuess.category(from: "SC Heat 9U", sport: .baseball) == "9U–10U (46/65)")
        #expect(LevelGuess.category(from: "Storm 12u", sport: .baseball) == "11U–12U (50/70)")
        #expect(LevelGuess.category(from: "Tigers 13U", sport: .baseball) == "13U (54/80)")
        #expect(LevelGuess.category(from: "Lady Hawks 14U", sport: .softball) == "13U–14U")
        #expect(LevelGuess.category(from: "Heat 9U", sport: .softball) == "8U–10U")
        #expect(LevelGuess.category(from: "Mudcats 7 U", sport: .baseball) == "7U–8U (40/60)")
    }

    @Test func wordsInTheName() {
        #expect(LevelGuess.category(from: "Central JV", sport: .baseball) == "High school (60/90)")
        #expect(LevelGuess.category(from: "Central Varsity", sport: .softball) == "High school")
        #expect(LevelGuess.category(from: "Eagles Frosh", sport: .baseball) == "Frosh (60/90)")
        #expect(LevelGuess.category(from: "State College", sport: .baseball) == "College/pro (60/90)")
    }

    @Test func noGuess() {
        #expect(LevelGuess.category(from: "SC Heat", sport: .baseball) == nil)
        #expect(LevelGuess.category(from: "Heat 25U", sport: .baseball) == nil)
        #expect(LevelGuess.category(from: "Eagles Frosh", sport: .softball) == nil)   // softball has no Frosh
    }
}

struct ShareReportTests {
    private func tally(_ outs: Int, _ safe: Int, _ errors: Int = 0) -> RepTally {
        RepTally(Array(repeating: .out, count: outs) + Array(repeating: .safe, count: safe)
                 + Array(repeating: .error, count: errors))
    }

    @Test func reportMessageIsOneLine() {
        let report = PracticeReport(title: "SC Heat 9U", when: "Mon, Nov 30", intensity: .routine, grop: tally(11, 3, 1),
                                    change: .init(from: 0.667, to: 0.733, comparedWith: "vs last practice (Nov 28)"))
        #expect(report.text == "SC Heat 9U · Mon, Nov 30 · Routine: Ghost Out Percentage .733 (+.066)")
        let first = PracticeReport(title: "Ava", when: "Mon, Nov 30", intensity: .pressure, grop: tally(6, 0))
        #expect(first.text == "Ava · Mon, Nov 30 · Pressure: Ghost Out Percentage 1.000")
    }

    @Test func reportPlayTypesLeaveDoublePlaysToTheirOwnNumber() {
        let report = PracticeReport(title: "SC Heat 9U", when: "Mon, Nov 30", intensity: .routine, grop: tally(11, 3),
                                    doublePlays: tally(2, 1),
                                    playTypes: [.init(title: "Straight up", tally: tally(8, 2)),
                                                .init(title: PlayType.doublePlay.title, tally: tally(2, 1)),
                                                .init(title: "6-4-3", tally: tally(1, 0), isDetail: true),
                                                .init(title: "Backhand", tally: tally(3, 1))])
        #expect(report.playTypes.map(\.title) == ["Straight up", "Backhand"])
        #expect(report.doublePlays?.rateText == ".667")
    }
}

struct BackyardTests {
    @Test func readsTheBaseLengthFromTheAgeGroup() {
        #expect(Backyard.baseFeet(sport: .baseball, category: "9U–10U (46/65)") == 65)
        #expect(Backyard.baseFeet(sport: .baseball, category: "High school (60/90)") == 90)
        #expect(Backyard.baseFeet(sport: .softball, category: "High school") == 60)
    }

    @Test func shrinksOnlyTheTrips() {
        // High school shortstop: 4.3 on the field; 40 ft to the fielder and a 30 ft throw
        let t = Backyard.time(full: 4.3, position: .shortstop, sport: .baseball, category: "High school (60/90)",
                              toFielder: 40, throwFeet: 30)
        // transfer 4.3 - 140/75 - 125/105 = 1.24; + 40/75 + 30/105 = 2.06
        #expect(t == 2.1)
    }

    @Test func smallerFieldsMeanSlowerBallsAndThrows() {
        let hs = Backyard.time(full: 4.2, position: .shortstop, sport: .baseball, category: "High school (60/90)",
                               toFielder: 40, throwFeet: 30)
        let tenU = Backyard.time(full: 4.2, position: .shortstop, sport: .baseball, category: "9U–10U (46/65)",
                                 toFielder: 40, throwFeet: 30)
        #expect(tenU > hs)   // the same 40 ft takes a 10-year-old's grounder and throw longer
    }

    @Test func neverLongerThanTheFieldTime() {
        let t = Backyard.time(full: 4.3, position: .third, sport: .baseball, category: "High school (60/90)",
                              toFielder: 200, throwFeet: 200)
        #expect(t == 4.3)
        let tiny = Backyard.time(full: 4.3, position: .shortstop, sport: .baseball, category: "High school (60/90)",
                                 toFielder: 5, throwFeet: 5)
        #expect(tiny >= Backyard.minimumTransfer)
    }

    @Test func thirdToHomeThrowsHomeWithTheInfieldIn() {
        // High school shortstop drawn in: 100 ft each way. 3.4 on the field; 40 ft / 30 ft:
        // transfer 3.4 - 100/75 - 100/105 = 1.12; + 40/75 + 30/105 = 1.94
        let t = Backyard.time(full: 3.4, drill: "3rd to Home", position: .shortstop, sport: .baseball,
                              category: "High school (60/90)", toFielder: 40, throwFeet: 30)
        #expect(t == 1.9)
        #expect(Backyard.drills == ["Home to 1st", "3rd to Home"])
    }

    @Test func wholeTeamAndOutfieldUseShortstop() {
        let ss = Backyard.time(full: 4.3, position: .shortstop, sport: .baseball, category: "High school (60/90)",
                               toFielder: 40, throwFeet: 30)
        #expect(Backyard.time(full: 4.3, position: nil, sport: .baseball, category: "High school (60/90)",
                              toFielder: 40, throwFeet: 30) == ss)
        #expect(Backyard.time(full: 4.3, position: .center, sport: .baseball, category: "High school (60/90)",
                              toFielder: 40, throwFeet: 30) == ss)
    }
}
