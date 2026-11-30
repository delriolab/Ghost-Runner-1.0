import SwiftUI
import SwiftData

// MARK: - Training screen pieces

/// What the training screen needs for Pro; nil in the free app
struct ProTraining {
    var fielder: Binding<String>
    /// Who can be picked in this drill (only "Outfield" in the outfield drills)
    var fielderOptions: [Fielder]
    /// The play called (Home to 1st only); nil in other drills
    var playType: Binding<String>?
    /// "6 · Shortstop · Out" once logged, until the next rep starts
    var lastLogged: String?
    /// Voice logging state; nil when voice is off
    var voice: VoiceDisplay?
    var onUndo: () -> Void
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

/// Defensive Analytics: one row per team level (sport and age group), most recent first; each opens
/// that level's practices
struct RepHistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Rep.date, order: .reverse) private var reps: [Rep]
    @State private var openLevel: TeamLevel?

    var body: some View {
        List {
            if reps.isEmpty {
                Text("No reps yet. With Pro on, every rep is logged on the training screen: an out unless you call \u{201C}safe\u{201D}.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.label)
                    .listRowBackground(Theme.card)
            }
            ForEach(RepBreakdown.levels(reps)) { summary in
                Button { openLevel = summary.level } label: {
                    SummaryRow(title: summary.level.title,
                               detail: "Last practice \(summary.lastPractice.formatted(.dateTime.month().day())) · \(repCount(summary.reps))",
                               grop: summary.grop)
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Defensive Analytics")
        .navigationBarTitleDisplayMode(.inline)
        // Opened from state rather than nested NavigationLinks, which froze the app two levels deep
        .navigationDestination(item: $openLevel) { level in
            // Pushed screens don't always inherit the store, so hand it over
            LevelHistoryView(level: level).modelContainer(context.container)
        }
    }
}

/// One level's practices: its overall GROP on top, then one row per day
struct LevelHistoryView: View {
    let level: TeamLevel
    @Environment(\.modelContext) private var context
    @Query private var reps: [Rep]
    @State private var openDay: DayPick?
    @State private var showProgress = false

    /// A practice day picked to open
    struct DayPick: Identifiable {
        let day: Date
        var id: Date { day }
    }

    init(level: TeamLevel) {
        self.level = level
        let sport = level.sportRaw
        let category = level.category
        _reps = Query(filter: #Predicate<Rep> { $0.sportRaw == sport && $0.category == category },
                      sort: \Rep.date, order: .reverse)
    }

    var body: some View {
        let grop = RepBreakdown.gropTally(reps)
        List {
            Section {
                VStack(spacing: 4) {
                    Text("GROP · ALL PRACTICES")
                        .font(.caption.weight(.bold))
                        .tracking(1.5)
                        .foregroundStyle(Theme.label)
                    Text(grop.rateText)
                        .font(.system(size: 56, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                    Text("\(outCount(grop.outs)) in \(repCount(grop.reps))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.label)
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
                ForEach(RepBreakdown.days(reps)) { day in
                    Button { openDay = DayPick(day: day.day) } label: {
                        SummaryRow(title: day.day.formatted(.dateTime.weekday(.wide).month().day()),
                                   detail: repCount(day.reps), grop: day.grop)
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
        .navigationTitle(level.title)
        .navigationBarTitleDisplayMode(.inline)
        // The day report slides up as a sheet instead of a third pushed screen: going two pushes deep
        // froze the app on iPhone (but not in the simulator)
        .sheet(isPresented: $showProgress) {
            NavigationStack {
                TeamProgressView(level: level)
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
                DayReportView(day: pick.day, level: level)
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

/// "Saturday, Nov 28 / 15 reps        .733"
private struct SummaryRow: View {
    let title: String
    let detail: String
    let grop: RepTally

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.label)
            }
            Spacer()
            Text(grop.rateText)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.label)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// One practice day for one level: team GROP on top, then broken down by position, play type
/// or drill, then every rep (swipe to delete one)
struct DayReportView: View {
    let day: Date
    let level: TeamLevel
    @Environment(\.modelContext) private var context
    @Query private var reps: [Rep]
    @State private var breakdown = Breakdown.position

    enum Breakdown: String, CaseIterable, Identifiable {
        case position = "By position"
        case playType = "By play type"
        case drill = "By drill"
        var id: String { rawValue }
    }

    init(day: Date, level: TeamLevel) {
        self.day = day
        self.level = level
        let start = day
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        let sport = level.sportRaw
        let category = level.category
        _reps = Query(filter: #Predicate<Rep> {
            $0.date >= start && $0.date < end && $0.sportRaw == sport && $0.category == category
        }, sort: \Rep.date, order: .reverse)
    }

    private var tally: RepTally { RepBreakdown.gropTally(reps) }

    private var rows: [RepBreakdown.Row] {
        switch breakdown {
        case .position: RepBreakdown.byPosition(reps)
        case .playType: RepBreakdown.byPlayType(reps)
        case .drill: RepBreakdown.byDrill(reps)
        }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 4) {
                    Text(level.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.bottom, 4)
                    Text("TEAM GROP")
                        .font(.caption.weight(.bold))
                        .tracking(1.5)
                        .foregroundStyle(Theme.label)
                    Text(tally.rateText)
                        .font(.system(size: 64, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                    Text("\(outCount(tally.outs)) in \(repCount(tally.reps))" + (tally.errors > 0 ? " · \(tally.errors) E" : ""))
                        .font(.subheadline)
                        .foregroundStyle(Theme.label)
                    Text("Ghost Runner Out % · Home to 1st, not counting double plays")
                        .font(.caption)
                        .foregroundStyle(Theme.label)
                    if let turned = RepBreakdown.doublePlays(reps) {
                        Text("Double plays \(turned.rateText) · \(turned.outs) of \(turned.reps)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.top, 6)
                    }
                    if let steals = RepBreakdown.caughtStealing(reps) {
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
                Picker("Breakdown", selection: $breakdown) {
                    ForEach(Breakdown.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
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
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// "6 · Shortstop      9 of 11    .818"
private struct BreakdownRow: View {
    let row: RepBreakdown.Row

    var body: some View {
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
