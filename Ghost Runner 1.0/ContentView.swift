import SwiftUI
import SwiftData

struct ContentView: View {
    @StateObject private var bleManager = BLEManager()
    @Environment(\.scenePhase) private var scenePhase
    // Screen stays on while connected; may lock 2 minutes after the puck drops off
    @State private var screenAwake = ScreenAwake()

    // The coach's last setup, saved between launches
    @AppStorage("sport") private var savedSport = ""
    @AppStorage("baseballCategory") private var baseballCategory = ""
    @AppStorage("softballCategory") private var softballCategory = ""
    // Each sport remembers its own last drill (the shared "drill" key from earlier versions seeds both)
    @AppStorage("baseballDrill") private var baseballDrill = UserDefaults.standard.string(forKey: "drill") ?? StandardTimes.defaultDrill
    @AppStorage("softballDrill") private var softballDrill = UserDefaults.standard.string(forKey: "drill") ?? StandardTimes.defaultDrill
    @AppStorage("intensity") private var trainingIntensity: Intensity = .routine
    /// Backyard Sessions keep their own intensity, so they never change Training's
    @AppStorage("backyardIntensity") private var backyardIntensity: Intensity = .routine

    /// The intensity of whatever is open: a Backyard Session's or Training's
    private var intensity: Intensity {
        get { backyardSession ? backyardIntensity : trainingIntensity }
        nonmutating set {
            if backyardSession { backyardIntensity = newValue } else { trainingIntensity = newValue }
        }
    }
    @AppStorage("customTimeEnabled") private var customTimeEnabled = false
    @AppStorage("customTime") private var customTime: Double = 0

    // Always starts on the home screen
    @State private var path: [Sport] = []
    /// When the app last went to the background, to decide whether to return home
    @State private var backgroundedAt: Date?
    @State private var paused = false
    @State private var showGameBreak = false
    @State private var remainingTime: Double = 0
    @State private var timerRunning = false
    @State private var timer: Timer?
    /// Tag up: the fly ball arms it, the strike at the catch starts the timer
    @State private var tagUp = TagUpTrigger()
    @State private var tagUpTimeout: Task<Void, Never>?

    // Pro: log each rep's outcome. Off by default; nothing below runs while it's off.
    @AppStorage(ProAccess.enabledKey) private var proEnabled = false
    @AppStorage("proFielder") private var fielderRaw = Fielder.team.rawValue
    /// A Backyard Session (Pro, from the home screen): Home to 1st and 3rd to Home scaled to two
    /// measured distances (feet). Ends when the coach goes back home.
    @State private var backyardSession = false
    @AppStorage("proBackyardFielder") private var backyardFielder = 40
    @AppStorage("proBackyardThrow") private var backyardThrow = 30
    @AppStorage(VoiceListener.bluetoothMicKey) private var bluetoothMic = false
    /// Private training: "" for the team, or a player profile's id
    @AppStorage("proProfile") private var profileRaw = ""
    /// Who reps are for: "team:<id>", "player:<id>", or "" (a team with no name yet, listed by level)
    @AppStorage("proTrainingFor") private var trainingRaw = ""
    /// Delivery + Pop's own fielder (the catcher to start), so it never replaces the called position
    @AppStorage("proStealFielder") private var stealFielderRaw = Fielder.position(.catcher).rawValue
    /// The play called ("backhand", a double play); sticks like the fielder. Home to 1st only.
    @AppStorage("proPlayType") private var playTypeRaw = PlayType.standard.rawValue
    @State private var pendingRep: PendingRep?
    @State private var lastLogged: Rep?
    /// The rep logged at the last bat strike, for a "safe" or "error" said just before that strike
    @State private var repBeforeStrike: Rep?
    /// When lastLogged was logged, so a late "safe" (or "out") can still fix it before the next rep
    @State private var lastLoggedAt: Date?
    /// Logs the open rep as an out if nothing is called in time
    @State private var outTimer: Task<Void, Never>?
    /// Counts reps, so the out timer only logs the rep it was started for
    @State private var repSerial = 0
    /// When "turn two" was said without a fielder, so a number right after makes it that double play
    @State private var turnTwoAt: Date?
    @State private var showRepHistory = false
    // Pro voice: hands-free logging on the training screen
    @AppStorage("proVoice") private var voiceEnabled = true
    @AppStorage("proSayItBack") private var sayItBack = true
    @StateObject private var voice = VoiceListener()

    /// Listen only on the training screen, in the foreground, with Pro voice on
    private var shouldListen: Bool {
        proEnabled && voiceEnabled && !path.isEmpty && !showGameBreak && scenePhase == .active
    }

    /// The home screen: Training, Game Break, and with Pro, Backyard Session and Analytics
    private var home: SportSelectionView {
        var view = SportSelectionView(onTraining: { sport in startTraining(sport) },
                                      onGameBreak: { showGameBreak = true })
        if proEnabled {
            view.onBackyard = { sport in startBackyard(sport) }
            if ProStore.shared.container != nil { view.onRepHistory = { showRepHistory = true } }
        }
        return view
    }

    private func startTraining(_ sport: Sport) {
        backyardSession = false
        path.append(sport)
    }

    var body: some View {
        NavigationStack(path: $path) {
            home
                .navigationDestination(isPresented: $showGameBreak) {
                    GameBreakHomeView(bleManager: bleManager)
                }
                .navigationDestination(isPresented: $showRepHistory) {
                    if let container = ProStore.shared.container {
                        RepHistoryView().modelContainer(container)
                    }
                }
                .navigationDestination(for: Sport.self) { sport in
                    SetupView(
                        sport: sport,
                        category: categoryBinding(for: sport),
                        drill: drillBinding(for: sport),
                        intensity: Binding(get: { intensity }, set: { intensity = $0 }),
                        customTimeEnabled: customTimeEnabledBinding,
                        customTime: $customTime,
                        selectedTime: selectedTime,
                        remainingTime: remainingTime,
                        timerRunning: timerRunning,
                        connectionStatus: bleManager.connectionStatus,
                        batteryLevel: bleManager.batteryLevel,
                        paused: paused,
                        ballInAir: tagUp.ballHitAt != nil,
                        onTogglePause: togglePause,
                        onTestBuzzer: { SoundPlayer.shared.play() },
                        pro: proEnabled ? proTraining : nil
                    )
                }
        }
        .onChange(of: path) { _, newPath in
            if let sport = newPath.last {
                savedSport = sport.rawValue
                // The team or player being trained sets the age group (and so the ghost runner times)
                if proEnabled, levelOfCurrentTraining != nil { pickTraining(currentTraining) }
            } else {
                backyardSession = false
                // Back on the home screen: never leave the timer paused
                if paused { paused = false }
            }
            resetTagUp()
            clearRep()
        }
        .onChange(of: proEnabled) { clearRep() }
        .onChange(of: shouldListen) { _, listen in updateListening(listen) }
        // Backyard has no Hair on fire (it's hair on fire by design): Pressure instead
        .onChange(of: backyardApplies, initial: true) { _, on in
            guard on else { return }
            if intensity == .hairOnFire { intensity = .pressure }
            // Only the four infielders field in a backyard; anyone else hands over to short
            if !(currentFielder.position.map(Backyard.positions.contains) ?? false) {
                setCall(fielder: .position(.shortstop), playType: activePlayType.allowed(for: .shortstop) ? activePlayType : .standard)
            }
        }
        // Switching the mic takes a fresh start
        .onChange(of: bluetoothMic) {
            guard shouldListen else { return }
            updateListening(false)
            updateListening(true)
        }
        .onChange(of: baseballDrill) { _, drill in drillChanged(to: drill) }
        .onChange(of: softballDrill) { _, drill in drillChanged(to: drill) }
        .onAppear {
            voice.onCommand = handleVoice
            // The build with player profiles saved just the player's id
            if !profileRaw.isEmpty, trainingRaw.isEmpty {
                trainingRaw = "player:" + profileRaw
                profileRaw = ""
            }
            // The build before play types saved double plays as the fielder
            if fielderRaw.hasPrefix(Fielder.legacyDoublePlayPrefix) {
                playTypeRaw = PlayType.doublePlay.rawValue
                fielderRaw = Fielder(rawValue: fielderRaw).rawValue
            }
            screenAwake.update(connected: isConnected)
            // Hand the launch delay to BLEManager so it is sent as soon as the sensor connects
            bleManager.sendDelay(selectedDelay)
        }
        .onChange(of: selectedDelay) { _, newValue in
            bleManager.sendDelay(newValue)
        }
        .onReceive(bleManager.triggerPublisher) { _ in
            // Game Break has its own taps; never run the training countdown there.
            // While paused (coach talking), hits are ignored.
            guard !showGameBreak, !paused else { return }
            if let sport = path.last, TagUpTrigger.applies(to: drill(for: sport)) {
                tagUpHit()
            } else {
                startRep()
            }
        }
        .onChange(of: isConnected) { _, connected in
            screenAwake.update(connected: connected)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                backgroundedAt = Date()
            case .active:
                // Back after a real break (e.g. the phone locked): start again from the home screen
                if let since = backgroundedAt, HomeReturn.shouldGoHome(awayFor: Date().timeIntervalSince(since)) {
                    goHome()
                }
                backgroundedAt = nil
                // Unlocking the phone gives it time to reconnect before it may lock again
                screenAwake.update(connected: isConnected)
            default:
                break
            }
        }
        // The puck switches to Game Break taps only while those screens are open
        .onChange(of: showGameBreak) { _, isOpen in
            if isOpen {
                bleManager.enterGameMode()
            } else {
                bleManager.exitGameMode()
            }
        }
        // Vibrate when the countdown reaches zero (not when Stop cancels it), for noisy fields
        .sensoryFeedback(.warning, trigger: timerRunning) { wasRunning, isRunning in
            wasRunning && !isRunning && remainingTime <= 0
        }
    }

    private var isConnected: Bool {
        bleManager.connectionStatus.hasPrefix("Connected")
    }

    // MARK: - Selection

    private var currentSport: Sport {
        path.last ?? Sport(rawValue: savedSport) ?? .baseball
    }

    /// In a Backyard Session the backyard time; else the coach's custom time when it's switched on;
    /// otherwise the standard time from the table
    private var selectedTime: Double? {
        if backyardApplies, let full = standardTime {
            return Backyard.time(full: full, drill: drill(for: currentSport), position: currentFielder.position,
                                 sport: currentSport,
                                 category: category(for: currentSport),
                                 toFielder: Double(backyardFielder), throwFeet: Double(backyardThrow))
        }
        if customTimeEnabled, customTime > 0 {
            return customTime
        }
        return standardTime
    }

    /// A Backyard Session scales Home to 1st and 3rd to Home (Pro only)
    private var backyardApplies: Bool {
        proEnabled && backyardSession && Backyard.drills.contains(drill(for: currentSport))
    }

    /// Backyard Session from the home screen: the sport's training screen in backyard mode, starting
    /// on Home to 1st unless it's already on one of Backyard's two drills
    private func startBackyard(_ sport: Sport) {
        if !Backyard.drills.contains(drill(for: sport)) {
            drillBinding(for: sport).wrappedValue = PlayType.drill
        }
        backyardSession = true
        path.append(sport)
    }

    private var standardTime: Double? {
        StandardTimes.time(
            sport: currentSport,
            category: category(for: currentSport),
            drill: drill(for: currentSport),
            intensity: intensity
        )
    }

    /// Turning custom time on the first time starts the dial from the current standard time
    private var customTimeEnabledBinding: Binding<Bool> {
        Binding(
            get: { customTimeEnabled },
            set: { isOn in
                if isOn, customTime <= 0 {
                    customTime = CustomTime.adjusted(standardTime ?? 4.0, bySteps: 0)
                }
                customTimeEnabled = isOn
            }
        )
    }

    var selectedDelay: Double {
        selectedTime ?? 0
    }

    /// The saved age group for a sport, or its default if the saved one no longer exists
    private func category(for sport: Sport) -> String {
        let times = StandardTimes.table(for: sport)
        let saved = sport == .baseball ? baseballCategory : softballCategory
        return times.categories.contains(saved) ? saved : times.defaultCategory
    }

    private func goHome() {
        showGameBreak = false
        showRepHistory = false
        path = []
    }

    private func drill(for sport: Sport) -> String {
        let drills = StandardTimes.table(for: sport).drills
        let saved = sport == .baseball ? baseballDrill : softballDrill
        if drills.contains(saved) { return saved }
        return drills.contains(StandardTimes.defaultDrill) ? StandardTimes.defaultDrill : drills.first ?? ""
    }

    private func categoryBinding(for sport: Sport) -> Binding<String> {
        Binding(
            get: { category(for: sport) },
            set: { newValue in
                switch sport {
                case .baseball: baseballCategory = newValue
                case .softball: softballCategory = newValue
                }
            }
        )
    }

    private func drillBinding(for sport: Sport) -> Binding<String> {
        Binding(
            get: { drill(for: sport) },
            set: { newValue in
                switch sport {
                case .baseball: baseballDrill = newValue
                case .softball: softballDrill = newValue
                }
            }
        )
    }

    // MARK: - Pause

    /// Pausing ignores hits, and cancels a countdown in progress, while the coach is talking
    private func togglePause() {
        paused.toggle()
        if paused {
            stopTimer()
            resetTagUp()
        }
        // A rep interrupted by the pause isn't logged, and talk during the pause is forgotten
        if paused { clearRep() }
        voice.newCall()
    }

    // MARK: - Tag up

    private func tagUpHit() {
        let now = Date()
        // During a countdown, a hit is the next fly ball; it doesn't restart the runner
        if timerRunning {
            if !tagUp.isBallInAir(at: now) {
                tagUp.ballHit(at: now)
                waitForCatch()
            }
            return
        }
        if tagUp.hit(at: now) {
            tagUpTimeout?.cancel()
            startRep()
        } else {
            waitForCatch()
        }
    }

    /// The fly ball is up: wait for the catch, but not forever
    private func waitForCatch() {
        tagUpTimeout?.cancel()
        tagUpTimeout = Task { @MainActor in
            try? await Task.sleep(for: .seconds(TagUpTrigger.catchWindow))
            guard !Task.isCancelled else { return }
            tagUp.reset()
        }
    }

    private func resetTagUp() {
        tagUpTimeout?.cancel()
        tagUp.reset()
    }

    // MARK: - Pro rep logging

    /// A hit that starts the ghost runner; with Pro on, it also opens a rep to log
    private func startRep() {
        // The previous rep had no "safe" call: it was an out
        logPendingAsOut()
        repBeforeStrike = proEnabled ? lastLogged : nil
        startTimer()
        guard proEnabled, let sport = path.last else { return }
        // Player names are on hold; a player picked in an earlier test build counts for the team
        let saved = currentFielder
        let pending = PendingRep(
            fielder: saved.playerID == nil ? saved : .team,
            playType: activePlayType,
            profileID: currentProfileID,
            teamID: currentTeamID,
            players: ProStore.shared.players(),
            sport: sport,
            category: category(for: sport),
            drill: drill(for: sport),
            intensity: intensity,
            runnerTime: selectedDelay,
            usedCustomTime: customTimeEnabled
        )
        pendingRep = pending
        repSerial += 1
        let serial = repSerial
        lastLogged = nil
        lastLoggedAt = nil
        // A call underway as the ball is hit still counts; other talk from before the strike doesn't
        voice.batStrike()

        let deadline = RepCall.outDeadline(start: Date(), runnerTime: selectedDelay)
        outTimer?.cancel()
        outTimer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
            guard !Task.isCancelled, serial == repSerial else { return }
            logPendingAsOut()
        }
    }

    private func logPendingAsOut() {
        outTimer?.cancel()
        guard let pending = pendingRep else { return }
        lastLogged = ProStore.shared.record(pending, outcome: .out)
        lastLoggedAt = Date()
        pendingRep = nil
    }

    /// "Safe" or "out": logs the open rep, or fixes the one just logged (until the next rep)
    @discardableResult
    private func logCall(_ outcome: RepOutcome) -> Bool {
        if let pending = pendingRep {
            outTimer?.cancel()
            lastLogged = ProStore.shared.record(pending, outcome: outcome)
            lastLoggedAt = Date()
            pendingRep = nil
            return true
        }
        // A late call fixes the rep just logged; the same call again changes nothing (and isn't said back)
        if let rep = lastLogged, let at = lastLoggedAt, RepCall.canChange(loggedAt: at, now: Date()),
           rep.outcome != outcome {
            ProStore.shared.change(rep, to: outcome)
            return true
        }
        return false
    }

    /// Play types belong to Home to 1st only, so leaving it goes back to straight up; nothing
    /// carries into 3rd to Home or any other drill
    private func drillChanged(to drill: String) {
        resetTagUp()
        if drill != PlayType.drill, currentPlayType != .standard {
            playTypeRaw = PlayType.standard.rawValue
        }
    }

    /// The play called last; it sticks until another is called
    private var currentPlayType: PlayType { PlayType(rawValue: playTypeRaw) ?? .standard }

    /// Play types are called in Home to 1st only, and only when training a player: team drills move
    /// too fast to call the play every rep, so team practice tracks positions only (for now)
    private var playTypesApply: Bool {
        currentProfileID != nil && (path.last.map { drill(for: $0) == PlayType.drill } ?? false)
    }

    /// The play a rep gets: the one called where play types apply, otherwise straight up
    private var activePlayType: PlayType { playTypesApply ? currentPlayType : .standard }

    /// Who reps are for on this sport's screen: its named teams, then players. A plain "Team" (reps
    /// listed by level) only shows while the sport has no named team.
    private var trainingOptions: [TrainingOption] {
        guard let sport = path.last else { return [] }
        let teams = ProStore.shared.teams().filter { $0.sportRaw == sport.rawValue }
        // Players of this sport, and any not given a level yet
        let players = ProStore.shared.players().filter { $0.sportRaw.isEmpty || $0.sportRaw == sport.rawValue }
        return (teams.isEmpty ? [TrainingOption(id: "", title: "Team")] : [])
            + teams.map { TrainingOption(id: "team:\($0.id.uuidString)", title: $0.name) }
            + players.map { TrainingOption(id: "player:\($0.id.uuidString)", title: $0.name) }
    }

    /// The pick, if it's still a choice here; otherwise the first choice (a team)
    private var currentTraining: String {
        let options = trainingOptions
        return options.contains { $0.id == trainingRaw } ? trainingRaw : options.first?.id ?? ""
    }

    private var currentProfileID: UUID? {
        currentTraining.hasPrefix("player:") ? UUID(uuidString: String(currentTraining.dropFirst(7))) : nil
    }

    private var currentTeamID: UUID? {
        currentTraining.hasPrefix("team:") ? UUID(uuidString: String(currentTraining.dropFirst(5))) : nil
    }

    /// Picking a team or player also sets their age group, so the drills match their level
    private func pickTraining(_ id: String) {
        trainingRaw = id
        guard let sport = path.last, let level = levelOfCurrentTraining,
              StandardTimes.table(for: sport).categories.contains(level) else { return }
        categoryBinding(for: sport).wrappedValue = level
    }

    /// The age group of the team or player being trained; nil for a plain "Team" or a player without one
    private var levelOfCurrentTraining: String? {
        if let id = currentTeamID {
            return ProStore.shared.teams().first { $0.id == id }?.category
        }
        if let id = currentProfileID, let player = ProStore.shared.players().first(where: { $0.id == id }),
           !player.category.isEmpty {
            return player.category
        }
        return nil
    }

    private var fieldingKind: DrillFielding.Kind {
        DrillFielding.kind(for: path.last.map { drill(for: $0) } ?? "")
    }

    /// Who's fielding in the current drill: the outfield, Delivery + Pop's pick, or the called position
    private var currentFielder: Fielder {
        switch fieldingKind {
        case .outfield: .outfield
        case .stealing: Fielder(rawValue: stealFielderRaw)
        case .called: Fielder(rawValue: fielderRaw)
        }
    }

    /// The Fielding list for the current drill (Backyard: the four infielders)
    private var fielderOptions: [Fielder] {
        if backyardApplies { return Backyard.positions.map(Fielder.position) }
        return fieldingKind == .outfield ? [.outfield] : [.team] + Position.allCases.map(Fielder.position)
    }

    /// The coach named the fielder and/or the play: they stay the pick, and count for the open rep
    private func setCall(fielder: Fielder, playType: PlayType) {
        // Each kind of drill keeps its own fielder; the outfield drills are always the outfield
        let fielder = fieldingKind == .outfield ? Fielder.outfield : fielder
        switch fieldingKind {
        case .outfield: break
        case .stealing: stealFielderRaw = fielder.rawValue
        case .called: fielderRaw = fielder.rawValue
        }
        playTypeRaw = playType.rawValue
        if let pending = pendingRep {
            pendingRep = pending.crediting(fielder, playType: playType, players: ProStore.shared.players())
        }
    }

    private var proTraining: ProTraining {
        ProTraining(
            trainingFor: Binding(get: { currentTraining }, set: pickTraining),
            trainingOptions: trainingOptions,
            fielder: Binding(get: { currentFielder.rawValue }, set: pickFielder),
            fielderOptions: fielderOptions,
            playType: playTypesApply ? Binding(get: { playTypeRaw }, set: pickPlayType) : nil,
            backyard: backyardApplies ? BackyardSetting(toFielder: $backyardFielder, throwFeet: $backyardThrow) : nil,
            lastLogged: lastLogged.map { "\($0.fielderLabel) · \($0.outcome.title)" },
            voice: voiceEnabled ? VoiceDisplay(status: voice.status) : nil,
            onUndo: undoLastRep
        )
    }

    /// "Skip": a bad fungo or terrible hop isn't a rep. Drops the open rep, or removes the one just
    /// logged if the next bat strike hasn't come yet.
    private func skipRep() -> Bool {
        if pendingRep != nil {
            outTimer?.cancel()
            pendingRep = nil
            return true
        }
        if lastLogged != nil, let at = lastLoggedAt, RepCall.canChange(loggedAt: at, now: Date()) {
            undoLastRep()
            return true
        }
        return false
    }

    private func undoLastRep() {
        if let rep = lastLogged { ProStore.shared.delete(rep) }
        lastLogged = nil
        lastLoggedAt = nil
    }

    // MARK: - Pro voice

    private func updateListening(_ listen: Bool) {
        if listen {
            // Positions only for now; player names are on hold
            voice.roster = []
            Task { await voice.start() }
        } else {
            voice.stop()
        }
    }

    private func handleVoice(_ command: VoiceCommand) {
        guard proEnabled else { return }
        // "Ghost Runner pause" / "Ghost Runner resume" work like the Pause button
        if command.action == .pause || command.action == .resume {
            let wantPaused = command.action == .pause
            if wantPaused != paused {
                togglePause()
                if sayItBack { voice.say(paused ? "Paused" : "Resumed") }
            }
            return
        }
        guard !paused else { return }

        var said: [String] = []
        // A drill name switches drills first, so a play called with it ("home to first, backhand") counts
        // Intensity applies from the next bat strike; a rep already running keeps its time
        // Backyard is hair on fire by design, so that call doesn't apply there
        if let level = command.intensity, level != intensity, !(level == .hairOnFire && backyardApplies) {
            intensity = level
            said.append(level.title)
        }
        if let drill = command.drill, let sport = path.last, drill != self.drill(for: sport),
           StandardTimes.table(for: sport).drills.contains(drill),
           !backyardApplies || Backyard.drills.contains(drill) {   // Backyard: its two drills only
            drillBinding(for: sport).wrappedValue = drill
            said.append(Self.spokenDrill(drill))
        }
        let current = currentFielder
        // Outfield drills are always the outfield; a called position doesn't apply there. In Backyard only
        // the four infielders do.
        var named = fieldingKind == .outfield ? nil : command.fielder
        if backyardApplies, let who = named, !(who.position.map(Backyard.positions.contains) ?? false) { named = nil }
        var playType = playTypesApply ? command.playType : nil
        // "Turn two" alone, then a number: that number's double play
        if named != nil, playType == nil, playTypesApply, let at = turnTwoAt,
           Date().timeIntervalSince(at) <= DoublePlay.followUp {
            playType = .doublePlay
        }
        turnTwoAt = named == nil && playType == .doublePlay ? Date() : nil

        if named != nil || playType != nil {
            let (fielder, type) = CallChange.apply(fielder: named, playType: playType,
                                                   to: (current, activePlayType))
            // "Turn two" with an outfielder up waits for the number that says where it starts
            if let playType, type != playType { said.append("Turn two") }
            if fielder != current || type != activePlayType {
                setCall(fielder: fielder, playType: type)
                // Play types only exist in Home to 1st; elsewhere just the fielder is said back
                said.append(spokenCall(fielder, playTypesApply ? type : .standard))
            }
        }
        // "Safe" or "error" said as the next ball was hit: it's for the rep before
        if command.beforeStrike, let action = command.action {
            // None before it (the day's first ball): nothing to change
            guard let rep = repBeforeStrike else {
                if sayItBack, !said.isEmpty { voice.say(said.joined(separator: ", ")) }
                return
            }
            repBeforeStrike = nil
            switch action {
            case .safe, .out, .error:
                let outcome: RepOutcome = action == .safe ? .safe : action == .out ? .out : .error
                if rep.outcome != outcome {
                    ProStore.shared.change(rep, to: outcome)
                    said.append(outcome.title)
                }
            case .undo, .skip:
                ProStore.shared.delete(rep)
                said.append(action == .undo ? "Undone" : "Skipped")
            case .pause, .resume:
                break
            }
            if sayItBack, !said.isEmpty { voice.say(said.joined(separator: ", ")) }
            return
        }
        switch command.action {
        case .safe:
            if logCall(.safe) { said.append("Safe") }
        case .out:
            if logCall(.out) { said.append("Out") }
        case .error:
            if logCall(.error) { said.append("Error") }
        case .undo:
            if lastLogged != nil {
                undoLastRep()
                said.append("Undone")
            }
        case .skip:
            if skipRep() { said.append("Skipped") }
        case .pause, .resume, nil:
            break
        }
        if sayItBack, !said.isEmpty { voice.say(said.joined(separator: ", ")) }
    }

    /// Picked from the Fielding list: the play stays unless it can't be made there
    private func pickFielder(_ raw: String) {
        let fielder = Fielder(rawValue: raw)
        guard fieldingKind != .outfield else { return }
        setCall(fielder: fielder, playType: activePlayType.allowed(for: fielder.position) ? activePlayType : .standard)
    }

    /// Picked from the Play list
    private func pickPlayType(_ raw: String) {
        setCall(fielder: currentFielder, playType: PlayType(rawValue: raw) ?? .standard)
    }

    /// "Home to first", "Delivery and pop"
    static func spokenDrill(_ drill: String) -> String {
        drill.replacingOccurrences(of: " (steal 2nd)", with: "")
            .replacingOccurrences(of: "+", with: "and")
            .replacingOccurrences(of: "1st", with: "first")
            .replacingOccurrences(of: "2nd", with: "second")
            .replacingOccurrences(of: "3rd", with: "third")
    }

    /// "Shortstop", "Shortstop, backhand", "six four three, double play"
    private func spokenCall(_ fielder: Fielder, _ playType: PlayType) -> String {
        if playType == .doublePlay, let p = fielder.position, let route = DoublePlay.spoken(from: p) {
            return "\(route), double play"
        }
        let who = switch fielder {
        case .team: "Team"
        case .outfield: "Outfield"
        case .position(let p): p.title
        case .player(let id): ProStore.shared.players().first { $0.id == id }?.name ?? "Player"
        }
        return playType == .standard ? who : "\(who), \(playType.title.lowercased())"
    }

    private func clearRep() {
        outTimer?.cancel()
        repBeforeStrike = nil
        pendingRep = nil
        lastLogged = nil
        lastLoggedAt = nil
    }

    // MARK: - Countdown

    func startTimer() {
        stopTimer()
        // Fix the buzz time against the real clock so late or skipped ticks can't add drift
        let endTime = Date().addingTimeInterval(selectedDelay)
        remainingTime = selectedDelay
        timerRunning = true

        let newTimer = Timer(timeInterval: 0.01, repeats: true) { _ in
            remainingTime = max(0, endTime.timeIntervalSinceNow)
            if remainingTime <= 0 {
                stopTimer()
                SoundPlayer.shared.play()
            }
        }
        newTimer.tolerance = 0
        // .common keeps the timer firing while the UI is tracking touches
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    func stopTimer() {
        timer?.invalidate()
        timer = nil
        timerRunning = false
    }
}

/// When coming back to the app should start over on the home screen
enum HomeReturn {
    /// Quick switches away (reading a text mid-drill) keep their place; anything longer goes home
    static let awayThreshold: TimeInterval = 60

    static func shouldGoHome(awayFor seconds: TimeInterval) -> Bool {
        seconds >= awayThreshold
    }
}
