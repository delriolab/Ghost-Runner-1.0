import SwiftUI
import SwiftData

// MARK: - Training screen pieces

/// What the training screen needs for Pro; nil in the free app
/// A named team, a player, or "Team" (no name yet), for the Training for row
struct TrainingOption: Identifiable, Equatable {
    /// "team:<id>", "player:<id>", or "" for a team with no name yet
    let id: String
    let title: String
}

struct ProTraining {
    /// Who the reps are for (see TrainingOption.id)
    var trainingFor: Binding<String>
    /// Teams first, then players
    var trainingOptions: [TrainingOption]
    var fielder: Binding<String>
    /// Who can be picked in this drill (only "Outfield" in the outfield drills)
    var fielderOptions: [Fielder]
    /// The play called (Home to 1st only); nil in other drills
    var playType: Binding<String>?
    /// Backyard distances (Home to 1st and 3rd to Home); nil in other drills
    var backyard: BackyardSetting? = nil
    /// "6 · Shortstop · Out" once logged, until the next rep starts
    var lastLogged: String?
    /// Voice logging state; nil when voice is off
    var voice: VoiceDisplay?
    var onUndo: () -> Void
}

/// Backyard on or off and the two measured distances, in feet
struct BackyardSetting {
    var isOn: Binding<Bool>
    var toFielder: Binding<Int>
    var throwFeet: Binding<Int>
}

/// The microphone line on the training screen
struct VoiceDisplay: Equatable {
    var status: VoiceListener.Status

    var text: String {
        switch status {
        case .listening: "Listening · fielder 1\u{2013}9 · \u{201C}safe\u{201D}"
        case .off: "Voice starting…"
        case .denied: "Voice is off: allow Microphone and Speech Recognition for Ghost Runner in Settings"
        case .unavailable: "Voice isn't available right now"
        }
    }

    var symbol: String { status == .listening ? "mic.fill" : "mic.slash" }
    var color: Color { status == .listening ? Theme.accent : Theme.connecting }
}

/// "Fielding: 6 · Shortstop" and, in Home to 1st, "Play: Backhand" (player names are on hold for now)
struct FielderCard: View {
    var trainingFor: Binding<String>? = nil
    var trainingOptions: [TrainingOption] = []
    @Binding var fielder: String
    let options: [Fielder]
    var playType: Binding<String>?

    private var current: Fielder { Fielder(rawValue: fielder) }

    private var fielderOptions: [Fielder] { options }

    private var fielderTitle: Binding<String> {
        Binding(
            get: { current.title },
            set: { title in
                if let picked = fielderOptions.first(where: { $0.title == title }) { fielder = picked.rawValue }
            }
        )
    }

    /// "Double play (6-4-3)" when there's a route from the current spot; not offered where there isn't
    private func title(_ type: PlayType) -> String {
        guard type == .doublePlay, let name = current.position.flatMap(DoublePlay.name(from:)) else { return type.title }
        return "\(type.title) (\(name))"
    }

    private var playOptions: [PlayType] { PlayType.allCases.filter { $0.allowed(for: current.position) } }

    var body: some View {
        VStack(spacing: 0) {
            // Shown once there's a choice, or a named team to show
            if let trainingFor, trainingOptions.count > 1 || trainingOptions.first?.id.isEmpty == false {
                PickerRow(label: "Training for", options: trainingOptions.map(\.title), selection: Binding(
                    get: { trainingOptions.first { $0.id == trainingFor.wrappedValue }?.title ?? "Team" },
                    set: { title in
                        trainingFor.wrappedValue = trainingOptions.first { $0.title == title }?.id ?? ""
                    }
                ))
                Rectangle()
                    .fill(Theme.divider)
                    .frame(height: 0.5)
                    .padding(.leading, 16)
            }
            PickerRow(label: "Fielding", options: fielderOptions.map(\.title), selection: fielderTitle)
            if let playType {
                Rectangle()
                    .fill(Theme.divider)
                    .frame(height: 0.5)
                    .padding(.leading, 16)
                PickerRow(label: "Play", options: playOptions.map(title), selection: Binding(
                    get: { title(PlayType(rawValue: playType.wrappedValue) ?? .standard) },
                    set: { picked in
                        if let type = playOptions.first(where: { title($0) == picked }) {
                            playType.wrappedValue = type.rawValue
                        }
                    }
                ))
            }
        }
        .card()
    }
}

/// "SHORTSTOP · BACKHAND" under the timer: readable from home plate, so the coach can check who's
/// up and the play without walking to the phone
struct FieldingBanner: View {
    /// Fielder.rawValue
    let fielder: String
    /// PlayType.rawValue in Home to 1st; nil in other drills
    let playType: String?

    private var text: String {
        let who = Fielder(rawValue: fielder)
        let name = who.position?.title ?? who.title
        guard let type = playType.flatMap(PlayType.init(rawValue:)) else { return name.uppercased() }
        return "\(name) · \(type.title)".uppercased()
    }

    var body: some View {
        Text(text)
            .font(.title2.weight(.heavy))
            .tracking(1)
            .foregroundStyle(Theme.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Fielding: \(text.lowercased())")
    }
}

/// The mic line, then "Logged … Undo" once a rep is logged (calls are by voice; no buttons to tap)
struct OutcomeBar: View {
    let pro: ProTraining

    var body: some View {
        VStack(spacing: 8) {
            if let voice = pro.voice {
                Label(voice.text, systemImage: voice.symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(voice.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
            if let lastLogged = pro.lastLogged {
                HStack {
                    Label("Logged: \(lastLogged)", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    Button("Undo", action: pro.onUndo)
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .card()
            }
        }
    }
}

// MARK: - History

/// Defensive Analytics: Teams (one row per team level) or Players (private training profiles).
/// Each row shows GROP per intensity and opens that team's or player's practices.
struct RepHistoryView: View {
    @Environment(\.modelContext) private var context
    // One unfiltered query, split in code: two filtered live queries here redrew the screen endlessly
    @Query(sort: \Rep.date, order: .reverse) private var allReps: [Rep]
    /// The reps read once, refreshed when reps or teams are added or removed (reading stored reps
    /// for every row made these screens slow)
    @State private var facts: [RepFact] = []
    /// Team reps from before named teams (or with none picked), listed by level
    private var levelReps: [RepFact] { facts.filter { $0.profileKey.isEmpty && $0.teamKey.isEmpty } }
    private var playerReps: [RepFact] { facts.filter { !$0.profileKey.isEmpty } }
    @Query(sort: \Player.createdAt) private var players: [Player]
    @Query(sort: \Team.createdAt) private var teamList: [Team]
    @State private var teamEdit: TeamEditor.Mode?
    @State private var deletingTeam: Team?
    @State private var confirmingTeamDelete = false
    @State private var group: Group = .teams
    @State private var openScope: RepScope?
    @State private var playerEdit: PlayerEditor.Mode?
    @State private var deleting: Player?
    @State private var confirmingDelete = false

    enum Group: String, CaseIterable, Identifiable {
        case teams = "Teams"
        case players = "Players"
        var id: String { rawValue }
    }

    var body: some View {
        List {
            Section {
                PillPicker(options: Group.allCases, selection: $group, title: \.rawValue)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if group == .teams {
                teams
            } else {
                playerList
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Defensive Analytics")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { facts = allReps.facts }
        .onChange(of: allReps.count) { facts = allReps.facts }
        .onChange(of: teamList.count) { facts = allReps.facts }
        // Opened from state rather than nested NavigationLinks, which froze the app two levels deep
        .navigationDestination(item: $openScope) { scope in
            // Pushed screens don't always inherit the store, so hand it over
            ScopeHistoryView(scope: scope).modelContainer(context.container)
        }
        .sheet(item: $playerEdit) { mode in
            PlayerEditor(mode: mode).modelContainer(context.container)
        }
        .sheet(item: $teamEdit) { mode in
            TeamEditor(mode: mode).modelContainer(context.container)
        }
        .confirmationDialog("Delete this team?", isPresented: $confirmingTeamDelete,
                            titleVisibility: .visible, presenting: deletingTeam) { team in
            Button("Delete \(team.name) and all of its reps", role: .destructive) { delete(team) }
        } message: { _ in
            Text("Other teams and players aren\u{2019}t affected.")
        }
        .confirmationDialog("Delete this player?", isPresented: $confirmingDelete,
                            titleVisibility: .visible, presenting: deleting) { player in
            Button("Delete \(player.name) and all of \(player.name)\u{2019}s reps", role: .destructive) {
                delete(player)
            }
        } message: { player in
            Text("Team stats aren\u{2019}t affected.")
        }
    }

    @ViewBuilder private var teams: some View {
        Section {
            Button { teamEdit = .add } label: {
                Label("Add team", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
            }
            .listRowBackground(Theme.card)
            if teamList.isEmpty && levelReps.isEmpty {
                Text("Add each team you coach with its name, sport and age group, then pick it under \u{201C}Training for\u{201D} on the training screen. Two teams at the same age group stay separate.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.label)
                    .listRowBackground(Theme.card)
            }
            ForEach(teamList) { team in
                let reps = facts.filter { $0.teamKey == team.id.uuidString }
                Button { openScope = .namedTeam(id: team.id, name: team.name) } label: {
                    SummaryRow(title: team.name,
                               detail: "\(team.sport.title) · \(team.category) · "
                                   + (reps.first.map { "Last practice \($0.date.formatted(.dateTime.month().day()))" } ?? "No reps yet"),
                               byIntensity: RepBreakdown.gropByIntensity(reps))
                }
                .swipeActions {
                    Button("Delete", role: .destructive) {
                        deletingTeam = team
                        confirmingTeamDelete = true
                    }
                    Button("Edit") { teamEdit = .rename(team) }
                        .tint(Theme.chartEarlier)
                }
                .listRowBackground(Theme.card)
            }
        }
        // Team reps from before named teams, by level; swipe to give one a name
        if !levelReps.isEmpty {
            Section {
                ForEach(RepBreakdown.levels(levelReps)) { summary in
                    Button { openScope = .team(summary.level) } label: {
                        SummaryRow(title: summary.level.title,
                                   detail: "Last practice \(summary.lastPractice.formatted(.dateTime.month().day())) · \(repCount(summary.reps))",
                                   byIntensity: summary.byIntensity)
                    }
                    .swipeActions {
                        Button("Name it") { teamEdit = .nameLevel(summary.level) }
                            .tint(Theme.chartEarlier)
                    }
                    .listRowBackground(Theme.card)
                }
            } header: {
                Text("Not named yet")
                    .foregroundStyle(Theme.label)
            } footer: {
                Text("Swipe left on one and tap Name it to turn it into a team, keeping its history.")
                    .foregroundStyle(Theme.label)
            }
        }
    }

    @ViewBuilder private var playerList: some View {
        Section {
            Button { playerEdit = .add } label: {
                Label("Add player", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
            }
            .listRowBackground(Theme.card)
            if players.isEmpty {
                Text("Players are for private training, by a coach or a parent. Pick the player under \u{201C}Training for\u{201D} on the training screen, and those reps go to the player instead of the team.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.label)
                    .listRowBackground(Theme.card)
            }
            ForEach(players) { player in
                let reps = playerReps.filter { $0.profileKey == player.id.uuidString }
                Button { openScope = .player(id: player.id, name: player.name) } label: {
                    SummaryRow(title: player.name,
                               detail: (player.levelTitle.map { $0 + " · " } ?? "No level yet · ")
                                   + (reps.first.map { "Last training \($0.date.formatted(.dateTime.month().day()))" } ?? "No reps yet"),
                               byIntensity: RepBreakdown.gropByIntensity(reps))
                }
                .swipeActions {
                    Button("Delete", role: .destructive) {
                        deleting = player
                        confirmingDelete = true
                    }
                    Button("Edit") { playerEdit = .edit(player) }
                        .tint(Theme.chartEarlier)
                }
                .listRowBackground(Theme.card)
            }
        }
    }

    private func delete(_ team: Team) {
        let key = team.id.uuidString
        let reps = (try? context.fetch(FetchDescriptor<Rep>(predicate: #Predicate { $0.teamKey == key }))) ?? []
        reps.forEach(context.delete)
        context.delete(team)
        try? context.save()
        deletingTeam = nil
    }

    private func delete(_ player: Player) {
        let key = player.id.uuidString
        let reps = (try? context.fetch(FetchDescriptor<Rep>(predicate: #Predicate { $0.profileKey == key }))) ?? []
        reps.forEach(context.delete)
        context.delete(player)
        try? context.save()
        deleting = nil
    }
}

/// Add a team, rename one, or name a level's existing reps (keeping their history)
struct TeamEditor: View {
    enum Mode: Identifiable {
        case add
        case rename(Team)
        case nameLevel(TeamLevel)

        var id: String {
            switch self {
            case .add: "add"
            case .rename(let team): "rename|\(team.id.uuidString)"
            case .nameLevel(let level): "level|\(level.id)"
            }
        }
    }

    let mode: Mode
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var sport = Sport.baseball
    @State private var category = ""
    /// Once the coach picks the age group, typing the name stops changing it
    @State private var levelTouched = false
    @FocusState private var focused: Bool

    private var categories: [String] { StandardTimes.table(for: sport).categories }

    /// Sport is picked for a new team; the age group for a new or edited team
    private var picksSport: Bool { if case .add = mode { return true } else { return false } }
    private var picksLevel: Bool {
        switch mode {
        case .add, .rename: true
        case .nameLevel: false
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Team name", text: $name)
                        .textInputAutocapitalization(.words)
                        .focused($focused)
                } footer: {
                    if case .nameLevel = mode {
                        Text("Its reps so far move to this team.")
                    }
                }
                .listRowBackground(Theme.card)

                if picksLevel {
                    Section {
                        if picksSport {
                            Picker("Sport", selection: $sport) {
                                ForEach(Sport.allCases) { Text($0.title).tag($0) }
                            }
                        } else {
                            LabeledContent("Sport", value: sport.title)
                        }
                        Picker("Age group", selection: Binding(get: { category },
                                                           set: { category = $0; levelTouched = true })) {
                            ForEach(categories, id: \.self) { Text($0).tag($0) }
                        }
                    } footer: {
                        Text("Picking this team on the training screen sets its age group.")
                    }
                    .listRowBackground(Theme.card)
                } else if case .nameLevel(let level) = mode {
                    Section {
                        LabeledContent("Level", value: level.title)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            // "SC Heat 9U" → 9U–10U, as it's typed
            .onChange(of: name) {
                guard picksSport, !levelTouched,
                      let guess = LevelGuess.category(from: name, sport: sport) else { return }
                category = guess
            }
            .onChange(of: sport) {
                if !categories.contains(category) { category = StandardTimes.table(for: sport).defaultCategory }
            }
            .onAppear(perform: start)
        }
        .preferredColorScheme(.dark)
        .tint(Theme.text)
    }

    private var title: String {
        switch mode {
        case .add: "Add Team"
        case .rename: "Edit Team"
        case .nameLevel: "Name This Team"
        }
    }

    private func start() {
        switch mode {
        case .add:
            category = StandardTimes.table(for: sport).defaultCategory
        case .rename(let team):
            name = team.name
            sport = team.sport
            category = StandardTimes.table(for: sport).categories.contains(team.category)
                ? team.category : StandardTimes.table(for: sport).defaultCategory
        case .nameLevel:
            break
        }
        focused = true
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        switch mode {
        case .add:
            context.insert(Team(name: trimmed, sport: sport, category: category))
            try? context.save()
        case .rename(let team):
            team.name = trimmed
            team.category = category
            try? context.save()
        case .nameLevel(let level):
            ProStore.shared.name(level, as: trimmed)
        }
        dismiss()
    }
}

/// Add a player profile for private training, or edit one: name, sport and age group
struct PlayerEditor: View {
    enum Mode: Identifiable {
        case add
        case edit(Player)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let player): player.id.uuidString
            }
        }
    }

    let mode: Mode
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var sport = Sport.baseball
    @State private var category = ""
    /// Once the coach picks the age group, typing the name stops changing it
    @State private var levelTouched = false
    @FocusState private var focused: Bool

    private var categories: [String] { StandardTimes.table(for: sport).categories }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Player name", text: $name)
                        .textInputAutocapitalization(.words)
                        .focused($focused)
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("Sport", selection: $sport) {
                        ForEach(Sport.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Age group", selection: Binding(get: { category },
                                                           set: { category = $0; levelTouched = true })) {
                        ForEach(categories, id: \.self) { Text($0).tag($0) }
                    }
                } footer: {
                    Text("Picking this player under \u{201C}Training for\u{201D} sets the drills to this age group.")
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(isAdding ? "Add Player" : "Edit Player")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            // "SC Heat 9U" → 9U–10U, as it's typed
            .onChange(of: name) {
                guard isAdding, !levelTouched,
                      let guess = LevelGuess.category(from: name, sport: sport) else { return }
                category = guess
            }
            .onChange(of: sport) {
                if !categories.contains(category) { category = StandardTimes.table(for: sport).defaultCategory }
            }
            .onAppear(perform: start)
        }
        .preferredColorScheme(.dark)
        .tint(Theme.text)
    }

    private var isAdding: Bool { if case .add = mode { return true } else { return false } }

    private func start() {
        if case .edit(let player) = mode {
            name = player.name
            sport = player.sport ?? .baseball
            category = StandardTimes.table(for: sport).categories.contains(player.category)
                ? player.category : StandardTimes.table(for: sport).defaultCategory
        } else {
            category = StandardTimes.table(for: sport).defaultCategory
            focused = true
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        switch mode {
        case .add:
            context.insert(Player(name: trimmed, sport: sport, category: category))
        case .edit(let player):
            player.name = trimmed
            player.sportRaw = sport.rawValue
            player.category = category
        }
        try? context.save()
        dismiss()
    }
}

/// A team's or player's practices: GROP per intensity on top, Progress, then one row per day
struct ScopeHistoryView: View {
    let scope: RepScope
    @Environment(\.modelContext) private var context
    @Query private var reps: [Rep]
    @State private var openDay: DayPick?
    @State private var showProgress = false

    /// A practice day picked to open
    struct DayPick: Identifiable {
        let day: Date
        var id: Date { day }
    }

    init(scope: RepScope) {
        self.scope = scope
        _reps = Query(filter: scope.filter, sort: \Rep.date, order: .reverse)
    }

    var body: some View {
        let facts = reps.facts
        let byIntensity = RepBreakdown.gropByIntensity(facts)
        List {
            Section {
                VStack(spacing: 10) {
                    VStack(spacing: 2) {
                        Text(scope.gropLabel)
                            .font(.caption.weight(.bold))
                            .tracking(1.5)
                            .foregroundStyle(Theme.label)
                        Text("All practices")
                            .font(.caption)
                            .foregroundStyle(Theme.label)
                    }
                    if byIntensity.isEmpty {
                        Text("No Home to 1st reps yet")
                            .font(.subheadline)
                            .foregroundStyle(Theme.label)
                    } else {
                        IntensityTiles(byIntensity: byIntensity)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Theme.card)

                Button { showProgress = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.xyaxis.line")
                            .foregroundStyle(Theme.accent)
                        Text("Progress")
                            .font(.headline)
                            .foregroundStyle(Theme.text)
                        Spacer()
                        Text("Trend · compare practices")
                            .font(.caption)
                            .foregroundStyle(Theme.label)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.label)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .listRowBackground(Theme.card)
            }
            Section {
                ForEach(RepBreakdown.days(facts)) { day in
                    Button { openDay = DayPick(day: day.day) } label: {
                        SummaryRow(title: day.day.formatted(.dateTime.weekday(.wide).month().day()),
                                   detail: repCount(day.reps), byIntensity: day.byIntensity)
                    }
                    .listRowBackground(Theme.card)
                }
            } header: {
                Text("Practices")
                    .foregroundStyle(Theme.label)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(scope.title)
        .navigationBarTitleDisplayMode(.inline)
        // The day report slides up as a sheet instead of a third pushed screen: going two pushes deep
        // froze the app on iPhone (but not in the simulator)
        .sheet(isPresented: $showProgress) {
            NavigationStack {
                TeamProgressView(scope: scope)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showProgress = false }
                        }
                    }
            }
            .modelContainer(context.container)
            .preferredColorScheme(.dark)
            .tint(Theme.text)
        }
        .sheet(item: $openDay) { pick in
            NavigationStack {
                DayReportView(day: pick.day, scope: scope, earlier: reps.facts.filter { $0.date < pick.day })
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { openDay = nil }
                        }
                    }
            }
            .modelContainer(context.container)
            .preferredColorScheme(.dark)
            .tint(Theme.text)
        }
    }
}

/// "1 rep", "15 reps"
func repCount(_ n: Int) -> String { n == 1 ? "1 rep" : "\(n) reps" }

/// "1 out", "11 outs"
func outCount(_ n: Int) -> String { n == 1 ? "1 out" : "\(n) outs" }

/// "Saturday, Nov 28 / 15 reps", then GROP for each intensity: "Routine .850  Pressure .700"
private struct SummaryRow: View {
    let title: String
    let detail: String
    let byIntensity: [IntensityGROP]

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.label)
                }
                if !byIntensity.isEmpty {
                    HStack(spacing: 16) {
                        ForEach(byIntensity) { item in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.bucket.title)
                                    .font(.caption2)
                                    .foregroundStyle(Theme.label)
                                Text(item.grop.rateText)
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.text)
                            }
                        }
                    }
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.label)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// GROP per intensity as tiles: "Routine / .850 / 34 of 40"
struct IntensityTiles: View {
    let byIntensity: [IntensityGROP]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(byIntensity) { item in
                VStack(spacing: 2) {
                    Text(item.bucket.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(item.grop.rateText)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.text)
                    OutcomeSplitBar(tally: item.grop, height: 5, showsKey: false)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 2)
                    Text("\(item.grop.outs) of \(item.grop.reps)")
                        .font(.caption2)
                        .foregroundStyle(Theme.label)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Theme.cardPressed, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

/// Picks which intensity a report shows; intensities are never blended. Only the ones used appear.
struct IntensityPicker: View {
    let available: [IntensityBucket]
    @Binding var selection: IntensityBucket

    var body: some View {
        if available.count > 1 {
            PillPicker(options: available, selection: $selection, title: \.title)
        } else if let only = available.first {
            Text("All reps here were \(only.title.lowercased())")
                .font(.caption)
                .foregroundStyle(Theme.label)
        }
    }
}

/// One practice day for a team or player, at one intensity at a time: GROP on top, then broken down
/// by position, play type or drill, then every rep (swipe to delete one)
struct DayReportView: View {
    let day: Date
    let scope: RepScope
    /// The team's or player's reps before this day, for "vs last practice"
    var earlier: [RepFact] = []
    @Environment(\.modelContext) private var context
    @Query private var reps: [Rep]
    @State private var breakdown = Breakdown.position
    @State private var bucket: IntensityBucket?
    /// The day's reps read once (refreshed when one is deleted)
    @State private var facts: [RepFact] = []

    enum Breakdown: String, CaseIterable, Identifiable {
        case position = "By position"
        case playType = "By play type"
        case drill = "By drill"
        var id: String { rawValue }
    }

    init(day: Date, scope: RepScope, earlier: [RepFact] = []) {
        self.day = day
        self.scope = scope
        self.earlier = earlier
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        _reps = Query(filter: scope.filter(from: day, to: end), sort: \Rep.date, order: .reverse)
    }

    private var available: [IntensityBucket] { RepBreakdown.buckets(facts) }

    /// The intensity shown: the one picked, else the first used (Routine when there is any)
    private var shown: IntensityBucket { bucket.flatMap { available.contains($0) ? $0 : nil } ?? available.first ?? .routine }

    /// The day's reps at the intensity shown; every number on the page comes from these
    private var scoped: [RepFact] {
        let shown = shown   // once, not once per rep
        return facts.filter { $0.bucket == shown }
    }

    private var tally: RepTally { RepBreakdown.gropTally(scoped) }

    /// This practice vs the one before it at the same intensity (the last with Home to 1st reps)
    private var changeSinceLastPractice: TeamProgress.Change? {
        let shown = shown
        guard let to = tally.outRate,
              let last = TeamProgress.trend(earlier.filter { $0.bucket == shown }).last else { return nil }
        return .init(from: last.rate, to: to,
                     comparedWith: "vs last practice (\(last.day.formatted(.dateTime.month(.abbreviated).day())))")
    }

    /// What the Share button sends
    private var report: PracticeReport {
        let scoped = scoped
        return PracticeReport(title: scope.title,
                              when: day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                              intensity: shown, grop: RepBreakdown.gropTally(scoped),
                              change: changeSinceLastPractice,
                              doublePlays: RepBreakdown.doublePlays(scoped),
                              caughtStealing: RepBreakdown.caughtStealing(scoped),
                              positions: RepBreakdown.byPosition(scoped),
                              playTypes: RepBreakdown.byPlayType(scoped))
    }

    private var rows: [RepBreakdown.Row] {
        switch breakdown {
        case .position: RepBreakdown.byPosition(scoped)
        case .playType: RepBreakdown.byPlayType(scoped)
        case .drill: RepBreakdown.byDrill(scoped)
        }
    }

    var body: some View {
        List {
            Section {
                IntensityPicker(available: available,
                                selection: Binding(get: { shown }, set: { bucket = $0 }))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                VStack(spacing: 4) {
                    Text(scope.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.bottom, 4)
                    Text(scope.gropLabel)
                        .font(.caption.weight(.bold))
                        .tracking(1.5)
                        .foregroundStyle(Theme.label)
                    Text(shown.title)
                        .font(.caption)
                        .foregroundStyle(Theme.label)
                    Text(tally.rateText)
                        .font(.system(size: 64, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                    Text("\(outCount(tally.outs)) in \(repCount(tally.reps))" + (tally.errors > 0 ? " · \(tally.errors) E" : ""))
                        .font(.subheadline)
                        .foregroundStyle(Theme.label)
                    OutcomeSplitBar(tally: tally)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                    Text("Home to 1st, not counting double plays")
                        .font(.caption)
                        .foregroundStyle(Theme.label)
                    if let turned = RepBreakdown.doublePlays(scoped) {
                        Text("Double plays \(turned.rateText) · \(turned.outs) of \(turned.reps)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.top, 6)
                    }
                    if let steals = RepBreakdown.caughtStealing(scoped) {
                        Text("Caught stealing \(steals.rateText) · \(steals.outs) of \(steals.reps)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Theme.card)
            }

            Section {
                PillPicker(options: Breakdown.allCases, selection: $breakdown, title: \.rawValue)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                ForEach(rows) { row in
                    BreakdownRow(row: row)
                        .listRowBackground(Theme.card)
                }
            }

            Section {
                ForEach(reps) { rep in
                    RepRow(rep: rep)
                        .listRowBackground(Theme.card)
                }
                .onDelete { offsets in
                    for i in offsets { context.delete(reps[i]) }
                    try? context.save()
                }
            } header: {
                Text("All reps")
                    .foregroundStyle(Theme.label)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(day.formatted(.dateTime.weekday(.abbreviated).month().day()))
        .toolbar {
            if !scoped.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    ShareReportButton(report: report)
                }
            }
        }
        .onAppear { facts = reps.facts }
        .onChange(of: reps.count) { facts = reps.facts }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// How a set of reps ended, as one bar: out | safe | error, always in that order, sized by count,
/// with a 2pt gap between parts. The key underneath gives the counts, so color is never the only cue.
struct OutcomeSplitBar: View {
    let tally: RepTally
    var height: CGFloat = 8
    var showsKey = true

    private var parts: [(count: Int, color: Color, label: String)] {
        [(tally.outs, Theme.outcomeOut, "out"), (tally.safe, Theme.outcomeSafe, "safe"),
         (tally.errors, Theme.outcomeError, tally.errors == 1 ? "error" : "errors")]
            .filter { $0.count > 0 }
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let gaps = CGFloat(max(parts.count - 1, 0)) * 2
                let total = CGFloat(max(tally.reps, 1))
                HStack(spacing: 2) {
                    ForEach(parts, id: \.label) { part in
                        part.color
                            .frame(width: max(2, (geo.size.width - gaps) * CGFloat(part.count) / total))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: height / 2, style: .continuous))
            }
            .frame(height: height)
            if showsKey {
                HStack(spacing: 14) {
                    ForEach(parts, id: \.label) { part in
                        HStack(spacing: 5) {
                            Circle().fill(part.color).frame(width: 8, height: 8)
                            Text("\(part.count) \(part.label)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(Theme.label)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(parts.map { "\($0.count) \($0.label)" }.joined(separator: ", "))
    }
}

/// "6 · Shortstop      9 of 11    .818", with its out | safe | error bar underneath
private struct BreakdownRow: View {
    let row: RepBreakdown.Row

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading
            OutcomeSplitBar(tally: row.tally, height: 6, showsKey: false)
                .padding(.leading, row.isDetail ? 16 : 0)
        }
        .padding(.vertical, 2)
    }

    private var heading: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(row.title)
                .font(row.isDetail ? .subheadline : .body)
                .foregroundStyle(row.isDetail ? Theme.label : Theme.text)
                .padding(.leading, row.isDetail ? 16 : 0)
            Spacer()
            Text("\(row.tally.outs) of \(row.tally.reps)" + (row.tally.errors > 0 ? " · \(row.tally.errors) E" : ""))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.label)
            Text(row.tally.rateText)
                .font(.body.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .frame(minWidth: 56, alignment: .trailing)
        }
    }
}

private struct RepRow: View {
    let rep: Rep

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(rep.fielderLabel)
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.label)
            }
            Spacer()
            Text(rep.outcome.title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(color)
        }
    }

    private var detail: String {
        let time = String(format: rep.usedCustomTime ? "%.2f s" : "%.1f s", rep.runnerTime)
        return [rep.date.formatted(date: .omitted, time: .shortened), rep.drill,
                rep.intensity?.title ?? "", time]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var color: Color {
        switch rep.outcome {
        case .out: Theme.ready
        case .safe: Theme.alert
        case .error, .gloveError, .throwingError: Theme.connecting
        }
    }
}

// MARK: - Voice log

/// The last things voice heard: ✓ understood, ✗ ignored. Newest first.
struct VoiceLogView: View {
    @ObservedObject private var log = VoiceLog.shared

    var body: some View {
        List {
            if log.entries.isEmpty {
                Text("Nothing heard yet. Open the training screen with Pro and voice on, then talk.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.label)
                    .listRowBackground(Theme.card)
            }
            ForEach(log.entries) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: entry.understoodAs == nil ? "xmark.circle" : "checkmark.circle.fill")
                        .foregroundStyle(entry.understoodAs == nil ? Theme.label : Theme.ready)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\u{201C}\(entry.heard)\u{201D}")
                            .foregroundStyle(Theme.text)
                        if let other = entry.understoodAs, other != entry.heard {
                            Text("Understood as \u{201C}\(other)\u{201D}")
                                .font(.caption)
                                .foregroundStyle(Theme.ready)
                        }
                        Text(entry.date.formatted(date: .omitted, time: .standard))
                            .font(.caption)
                            .foregroundStyle(Theme.label)
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Voice Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Clear") { log.clear() }
                    .disabled(log.entries.isEmpty)
            }
        }
    }
}

// MARK: - Home and Settings

/// Home screen card into Defensive Analytics (Pro only)
struct RepHistoryCardLabel: View {
    var body: some View {
        HStack(alignment: .center) {
            Text("Defensive Analytics")
                .font(.title2.weight(.heavy))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text("PRO")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Theme.accent, in: Capsule())
            Spacer()
            Image(systemName: "chevron.right")
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.accent)
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .frame(maxWidth: .infinity, minHeight: 80)
    }
}
