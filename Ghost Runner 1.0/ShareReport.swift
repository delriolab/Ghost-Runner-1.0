import SwiftUI
import Charts
import CoreTransferable
import UniformTypeIdentifiers

/// A report to send to parents, a player or a club director: one image (ReportCard) with a one-line
/// message under it. The headline with its change, the out | safe | error split, double plays and
/// caught stealing as one number each, the trend (Progress), and positions and play types.
struct PracticeReport {
    /// "SC Heat 9U"
    let title: String
    /// "Mon, Nov 30" or "Last 30 days"
    let when: String
    let intensity: IntensityBucket
    let grop: RepTally
    /// Day report: vs the last practice. Progress: vs the period before.
    var change: TeamProgress.Change?
    var doublePlays: RepTally?
    var caughtStealing: RepTally?
    var trend: [TeamProgress.Point] = []
    var positions: [RepBreakdown.Row] = []
    /// Straight up, on the run, backhand, one hand. Double plays are their own number, so they and
    /// their routes are left out here.
    var playTypes: [RepBreakdown.Row] = []

    init(title: String, when: String, intensity: IntensityBucket, grop: RepTally, change: TeamProgress.Change? = nil,
         doublePlays: RepTally? = nil, caughtStealing: RepTally? = nil, trend: [TeamProgress.Point] = [],
         positions: [RepBreakdown.Row] = [], playTypes: [RepBreakdown.Row] = []) {
        self.title = title
        self.when = when
        self.intensity = intensity
        self.grop = grop
        self.change = change
        self.doublePlays = doublePlays
        self.caughtStealing = caughtStealing
        self.trend = trend
        self.positions = positions
        self.playTypes = playTypes.filter { !$0.isDetail && $0.title != PlayType.doublePlay.title }
    }

    var subject: String { "\(title) · \(when)" }

    /// The message under the image: "SC Heat 9U · Mon, Nov 30 · Routine: Ghost Out Percentage .733 (+.067)"
    var text: String {
        "\(title) · \(when) · \(intensity.title): Ghost Out Percentage \(grop.rateText)"
            + (change.map { " (\(TeamProgress.deltaText($0.delta)))" } ?? "")
    }
}

/// The report as a PNG, drawn only when it's actually shared
struct ReportImage: Transferable {
    let report: PracticeReport

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            try await item.png()
        }
        .suggestedFileName("Ghost Runner report.png")
    }

    /// Drawing happens on the main thread, like any view
    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(content: ReportCard(report: report))
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

/// The Share button for a report; "Share" with the usual icon
struct ShareReportButton: View {
    let report: PracticeReport

    var body: some View {
        ShareLink(item: ReportImage(report: report),
                  subject: Text(report.subject),
                  message: Text(report.text),
                  preview: SharePreview(report.subject, image: Image(systemName: "chart.bar.xaxis"))) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}

/// The shared image: header, headline card, trend (Progress only), then positions and play types
struct ReportCard: View {
    let report: PracticeReport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("GHOST RUNNER")
                    .font(.caption2.weight(.bold))
                    .tracking(2)
                    .foregroundStyle(Theme.accent)
                Text(report.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.text)
                Text("\(report.when) · \(report.intensity.title)")
                    .font(.footnote)
                    .foregroundStyle(Theme.label)
            }
            headline
            if report.trend.count >= 2 { trend }
            rows("By position", report.positions)
            rows("By play type", report.playTypes)
        }
        .padding(18)
        .frame(width: 360)
        .background(Theme.background)
        .environment(\.colorScheme, .dark)
    }

    private var headline: some View {
        VStack(spacing: 4) {
            Text("GHOST OUT PERCENTAGE")
                .font(.caption2.weight(.bold))
                .tracking(1.5)
                .foregroundStyle(Theme.label)
            Text(report.grop.rateText)
                .font(.system(size: 52, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
            if let change = report.change {
                let thousandths = Int((change.delta * 1000).rounded())
                Text(TeamProgress.deltaText(change.delta) + " " + change.comparedWith)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(thousandths > 0 ? Theme.ready : thousandths < 0 ? Theme.alert : Theme.label)
            }
            OutcomeSplitBar(tally: report.grop)
                .padding(.top, 8)
            let tiles = [report.doublePlays.map { ("Double plays", $0) }, report.caughtStealing.map { ("Caught stealing", $0) }]
                .compactMap { $0 }
            if !tiles.isEmpty {
                HStack(spacing: 8) {
                    ForEach(tiles, id: \.0) { label, tally in
                        VStack(spacing: 1) {
                            Text(label)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.label)
                            Text(tally.rateText)
                                .font(.title3.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.text)
                            Text("\(tally.outs) of \(tally.reps)")
                                .font(.caption2)
                                .foregroundStyle(Theme.label)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(Theme.cardPressed, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .card()
    }

    private var trend: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("By practice")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
            Chart(report.trend) { point in
                AreaMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .foregroundStyle(Theme.chartSeries.opacity(0.10))
                LineMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .foregroundStyle(Theme.chartSeries)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .foregroundStyle(Theme.chartSeries)
                    .symbolSize(30)
            }
            .chartYScale(domain: 0...1)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 0.5, 1]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.divider)
                    AxisValueLabel {
                        if let rate = value.as(Double.self) {
                            Text(RepTally.rateText(rate))
                                .font(.caption2)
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
            .frame(height: 100)
        }
        .padding(14)
        .card()
    }

    @ViewBuilder
    private func rows(_ heading: String, _ rows: [RepBreakdown.Row]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(heading)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.title)
                                .font(.footnote)
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Text("\(row.tally.outs) of \(row.tally.reps)")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(Theme.label)
                            Text(row.tally.rateText)
                                .font(.footnote.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.text)
                                .frame(minWidth: 42, alignment: .trailing)
                        }
                        OutcomeSplitBar(tally: row.tally, height: 4, showsKey: false)
                    }
                }
            }
            .padding(14)
            .card()
        }
    }
}
