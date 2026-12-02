import SwiftUI
import SwiftData
import Charts

/// A team's or player's progress at one intensity: GROP over a date range with its change, GROP by
/// practice as a line, and two practices compared position by position (or play type by play type)
struct TeamProgressView: View {
    let scope: RepScope
    @Query private var scopeReps: [Rep]
    @State private var range = TeamProgress.Range.days30
    @State private var bucket: IntensityBucket?
    @State private var selectedDate: Date?
    @State private var grouping = TeamProgress.Grouping.position
    @State private var fromDay: Date?
    @State private var toDay: Date?
    /// The reps read once (when the screen opens, or reps are added or removed); everything below
    /// is worked out from these copies, so switching ranges and dragging the chart stay quick
    @State private var facts: [RepFact] = []

    init(scope: RepScope) {
        self.scope = scope
        _scopeReps = Query(filter: scope.filter, sort: \Rep.date)
    }

    private var available: [IntensityBucket] { RepBreakdown.buckets(facts) }
    private var shown: IntensityBucket { bucket.flatMap { available.contains($0) ? $0 : nil } ?? available.first ?? .routine }
    /// Every rep at the intensity shown; intensities are never blended
    private var allReps: [RepFact] {
        let shown = shown   // once, not once per rep (that was over 2 million steps with 1,500 reps)
        return facts.filter { $0.bucket == shown }
    }

    private var reps: [RepFact] { TeamProgress.inRange(allReps, range) }
    private var points: [TeamProgress.Point] { TeamProgress.trend(reps) }
    /// Every practice day in the range, oldest first (also days with only double plays or steals)
    private var practiceDays: [Date] { RepBreakdown.days(reps).map(\.day).sorted() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // One filter row above everything it scopes
                Picker("Date range", selection: $range) {
                    ForEach(TeamProgress.Range.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                IntensityPicker(available: available, selection: Binding(get: { shown }, set: { bucket = $0 }))

                if reps.isEmpty {
                    Text(range == .all ? "No reps logged for this team yet."
                                       : "No practices in the last \(range.rawValue).")
                        .font(.subheadline)
                        .foregroundStyle(Theme.label)
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .card()
                } else {
                    headline
                    trendCard
                    compareCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.background)
        .navigationTitle("Progress")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !reps.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    ShareReportButton(report: report)
                }
            }
        }
        .onChange(of: range) { resetCompare() }
        .onChange(of: shown) { resetCompare() }
        .onAppear {
            facts = scopeReps.facts
            resetCompare()
        }
        .onChange(of: scopeReps.count) { facts = scopeReps.facts }
    }

    /// What the Share button sends: the headline, the trend, and the range's positions and play types
    private var report: PracticeReport {
        let reps = reps
        return PracticeReport(title: scope.title,
                              when: range == .all ? "All practices" : "Last \(range.rawValue)",
                              intensity: shown, grop: RepBreakdown.gropTally(reps),
                              change: TeamProgress.change(allReps, range: range),
                              doublePlays: RepBreakdown.doublePlays(reps),
                              caughtStealing: RepBreakdown.caughtStealing(reps),
                              practices: practiceDays.count,
                              trend: TeamProgress.trend(reps),
                              positions: RepBreakdown.byPosition(reps),
                              playTypes: RepBreakdown.byPlayType(reps))
    }

    /// Compare the first and latest practice in the range
    private func resetCompare() {
        fromDay = practiceDays.first
        toDay = practiceDays.count > 1 ? practiceDays.last : nil
        selectedDate = nil
    }

    // MARK: Headline

    private var headline: some View {
        let grop = RepBreakdown.gropTally(reps)
        let change = TeamProgress.change(allReps, range: range)
        return VStack(spacing: 6) {
            Text(scope.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
                .padding(.bottom, 2)
            Text(scope.gropLabel)
                .font(.caption.weight(.bold))
                .tracking(1.5)
                .foregroundStyle(Theme.label)
            Text(shown.title + " · " + (range == .all ? "all practices" : "last \(range.rawValue)"))
                .font(.caption)
                .foregroundStyle(Theme.label)
            Text(grop.rateText)
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(Theme.text)
            if let change {
                DeltaLabel(delta: change.delta, suffix: change.comparedWith)
                    .font(.subheadline.weight(.semibold))
            }
            Text("Home to 1st, not counting double plays")
                .font(.caption)
                .foregroundStyle(Theme.label)
                .multilineTextAlignment(.center)
            OutcomeSplitBar(tally: grop)
                .padding(.horizontal, 8)
                .padding(.top, 6)

            HStack(spacing: 8) {
                StatTile(label: "Practices", value: "\(practiceDays.count)", detail: repCount(grop.reps) + " Home to 1st")
                if let turned = RepBreakdown.doublePlays(reps) {
                    StatTile(label: "Double plays", value: turned.rateText, detail: "\(turned.outs) of \(turned.reps)")
                }
                if let steals = RepBreakdown.caughtStealing(reps) {
                    StatTile(label: "Caught stealing", value: steals.rateText, detail: "\(steals.outs) of \(steals.reps)")
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .card()
    }

    // MARK: Trend

    private var selectedPoint: TeamProgress.Point? {
        guard let selectedDate else { return nil }
        return points.min { abs($0.day.timeIntervalSince(selectedDate)) < abs($1.day.timeIntervalSince(selectedDate)) }
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Ghost Out Percentage by practice")
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                Spacer()
                // The one direct label: the latest practice; the crosshair reads the rest
                if let latest = points.last, points.count >= 2 {
                    Text("Latest \(latest.grop.rateText)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.label)
                }
            }
            if points.count < 2 {
                Text(points.isEmpty ? "No Home to 1st reps in this range yet."
                                    : "One practice so far. The line starts with the next one.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.label)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                trendChart
                    .frame(height: 220)
                Text("Touch and drag to read a practice")
                    .font(.caption)
                    .foregroundStyle(Theme.label)
            }
        }
        .padding(16)
        .card()
    }

    private var trendChart: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .foregroundStyle(Theme.chartSeries.opacity(0.10))
                LineMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .foregroundStyle(Theme.chartSeries)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .symbol { Dot(color: Theme.chartSeries) }
            }
            if let selected = selectedPoint {
                RuleMark(x: .value("Practice", selected.day, unit: .day))
                    .foregroundStyle(Theme.label.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        PracticeTooltip(point: selected)
                    }
            }
        }
        .chartYScale(domain: 0...1)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 0.25, 0.5, 0.75, 1]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Theme.divider)
                AxisValueLabel {
                    if let rate = value.as(Double.self) {
                        Text(RepTally.rateText(rate))
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(Theme.label)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .foregroundStyle(Theme.label)
            }
        }
        .chartXSelection(value: $selectedDate)
        .accessibilityLabel("Ghost Out Percentage by practice")
        .accessibilityValue(points.map { "\($0.day.formatted(.dateTime.month().day())): \($0.grop.rateText)" }
                                .joined(separator: ", "))
    }

    // MARK: Compare two practices

    private func dayTitle(_ day: Date) -> String { day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }

    private func dayBinding(_ day: Binding<Date?>) -> Binding<String> {
        Binding(
            get: { day.wrappedValue.map(dayTitle) ?? "—" },
            set: { title in day.wrappedValue = practiceDays.first { dayTitle($0) == title } }
        )
    }

    private func reps(on day: Date?) -> [RepFact] {
        guard let day else { return [] }
        let calendar = Calendar.current
        return reps.filter { calendar.isDate($0.date, inSameDayAs: day) }
    }

    private var compareCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Compare practices")
                .font(.headline)
                .foregroundStyle(Theme.text)
            if practiceDays.count < 2 {
                Text("Two practices in this range are needed to compare.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.label)
            } else {
                VStack(spacing: 0) {
                    PickerRow(label: "From", options: practiceDays.map(dayTitle), selection: dayBinding($fromDay))
                    Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 16)
                    PickerRow(label: "To", options: practiceDays.map(dayTitle), selection: dayBinding($toDay))
                }
                .background(Theme.cardPressed, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))

                Picker("Compare by", selection: $grouping) {
                    ForEach(TeamProgress.Grouping.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                // Legend: two series, so identity never rests on color alone
                HStack(spacing: 16) {
                    LegendKey(color: Theme.chartEarlier, text: fromDay.map(dayTitle) ?? "—")
                    LegendKey(color: Theme.chartSeries, text: toDay.map(dayTitle) ?? "—")
                }

                let rows = TeamProgress.compare(before: reps(on: fromDay), after: reps(on: toDay), by: grouping)
                if rows.isEmpty {
                    Text("Nothing to compare for these two practices.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.label)
                } else {
                    VStack(spacing: 14) {
                        ForEach(rows) { ComparisonRow(row: $0) }
                    }
                }
            }
        }
        .padding(16)
        .card()
    }
}

// MARK: - Pieces

/// An 8pt dot with a 2pt ring in the card color, so it stays clear where it sits on the line
private struct Dot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 9, height: 9)
            .padding(2)
            .background(Circle().fill(Theme.card))
    }
}

private struct LegendKey: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(text)
                .font(.caption)
                .foregroundStyle(Theme.label)
        }
    }
}

/// The crosshair readout: the value leads, the practice follows
private struct PracticeTooltip: View {
    let point: TeamProgress.Point

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(point.grop.rateText)
                .font(.headline)
                .foregroundStyle(Theme.text)
            Text(point.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.caption)
                .foregroundStyle(Theme.label)
            Text("\(outCount(point.grop.outs)) in \(repCount(point.grop.reps))")
                .font(.caption)
                .foregroundStyle(Theme.label)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.cardPressed, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.divider, lineWidth: 0.5))
    }
}

/// "Practices / 12 / 86 reps Home to 1st"
private struct StatTile: View {
    let label: String
    let value: String
    let detail: String

    var body: some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.label)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.text)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(Theme.label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Theme.cardPressed, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// "▲ +.083 vs the 30 days before" — up is good; arrow and sign carry it, not color alone
private struct DeltaLabel: View {
    let delta: Double
    var suffix: String = ""

    private var thousandths: Int { Int((delta * 1000).rounded()) }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: thousandths > 0 ? "arrow.up.right" : thousandths < 0 ? "arrow.down.right" : "equal")
            Text(TeamProgress.deltaText(delta) + (suffix.isEmpty ? "" : " " + suffix))
        }
        .foregroundStyle(thousandths > 0 ? Theme.ready : thousandths < 0 ? Theme.alert : Theme.label)
    }
}

/// One position (or play type): earlier → later on a 0 to 1.000 track, with the numbers beside it
private struct ComparisonRow: View {
    let row: TeamProgress.Comparison

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("\(row.before?.rateText ?? "—") → \(row.after?.rateText ?? "—")")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.label)
                if let delta = row.delta {
                    DeltaLabel(delta: delta)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            DumbbellTrack(before: row.before?.outRate, after: row.after?.outRate)
                .frame(height: 14)
            Text("\(row.before.map { "\($0.outs) of \($0.reps)" } ?? "no reps") → \(row.after.map { "\($0.outs) of \($0.reps)" } ?? "no reps")")
                .font(.caption2)
                .foregroundStyle(Theme.label)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A hairline 0–1.000 track with the earlier and later rates as dots, joined by a line
private struct DumbbellTrack: View {
    let before: Double?
    let after: Double?

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - 14
            let x: (Double) -> CGFloat = { 7 + CGFloat($0) * width }
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Theme.divider)
                    .frame(height: 1)
                    .frame(maxHeight: .infinity)
                if let before, let after {
                    Rectangle()
                        .fill(Theme.label.opacity(0.5))
                        .frame(width: abs(x(after) - x(before)), height: 2)
                        .offset(x: min(x(before), x(after)))
                        .frame(maxHeight: .infinity)
                }
                if let before {
                    Dot(color: Theme.chartEarlier).position(x: x(before), y: geo.size.height / 2)
                }
                if let after {
                    Dot(color: Theme.chartSeries).position(x: x(after), y: geo.size.height / 2)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
