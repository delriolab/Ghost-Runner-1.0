import SwiftUI
import Charts
import CoreTransferable
import UniformTypeIdentifiers

/// A report to send to parents, a player or a club director: one image (ReportCard) plus the same
/// numbers as plain text, so it still reads where the image doesn't show
struct PracticeReport {
    /// "SC Heat 9U"
    let title: String
    /// "Mon, Nov 30" or "Last 30 days"
    let when: String
    let intensity: IntensityBucket
    let grop: RepTally
    /// "+.053 vs the 30 days before"
    var change: TeamProgress.Change?
    var doublePlays: RepTally?
    var caughtStealing: RepTally?
    var practices: Int?
    var trend: [TeamProgress.Point] = []
    var positions: [RepBreakdown.Row] = []
    var playTypes: [RepBreakdown.Row] = []

    var subject: String { "\(title) · \(when)" }

    var text: String {
        var lines = ["\(title) · \(when) · \(intensity.title)",
                     "Ghost Out Percentage \(grop.rateText) (\(Self.counts(grop)))"]
        if let change { lines.append(TeamProgress.deltaText(change.delta) + " " + change.comparedWith) }
        if let practices { lines.append("\(practices) practice" + (practices == 1 ? "" : "s")) }
        if let doublePlays { lines.append("Double plays \(doublePlays.rateText) (\(doublePlays.outs) of \(doublePlays.reps))") }
        if let caughtStealing {
            lines.append("Caught stealing \(caughtStealing.rateText) (\(caughtStealing.outs) of \(caughtStealing.reps))")
        }
        for (heading, rows) in [("By position", positions), ("By play type", playTypes.filter { !$0.isDetail })]
        where !rows.isEmpty {
            lines.append("")
            lines.append(heading)
            lines += rows.map { "\($0.title): \($0.tally.rateText) (\($0.tally.outs) of \($0.tally.reps))" }
        }
        lines.append("")
        lines.append("Home to 1st, not counting double plays. From Ghost Runner Pro.")
        return lines.joined(separator: "\n")
    }

    /// "11 out, 4 safe, 1 error"
    static func counts(_ tally: RepTally) -> String {
        var parts = ["\(tally.outs) out", "\(tally.safe) safe"]
        if tally.errors > 0 { parts.append("\(tally.errors) " + (tally.errors == 1 ? "error" : "errors")) }
        return parts.joined(separator: ", ")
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

/// The shared image: a fixed-width card with the headline number, out | safe | error split, the
/// trend when there is one, and the position and play type rows
struct ReportCard: View {
    let report: PracticeReport

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            headline
            if report.trend.count >= 2 { trend }
            rows("By position", report.positions)
            rows("By play type", report.playTypes)
            Text("Home to 1st, not counting double plays · Ghost Runner Pro")
                .font(.caption2)
                .foregroundStyle(Theme.label)
                .frame(maxWidth: .infinity)
        }
        .padding(20)
        .frame(width: 380)
        .background(Theme.background)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("GHOST RUNNER")
                .font(.caption.weight(.bold))
                .tracking(2)
                .foregroundStyle(Theme.accent)
            Text(report.title)
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.text)
            Text("\(report.when) · \(report.intensity.title)")
                .font(.subheadline)
                .foregroundStyle(Theme.label)
        }
    }

    private var headline: some View {
        VStack(spacing: 6) {
            Text("GHOST OUT PERCENTAGE")
                .font(.caption.weight(.bold))
                .tracking(1.5)
                .foregroundStyle(Theme.label)
            Text(report.grop.rateText)
                .font(.system(size: 60, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
            if let change = report.change {
                let thousandths = Int((change.delta * 1000).rounded())
                Text(TeamProgress.deltaText(change.delta) + " " + change.comparedWith)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(thousandths > 0 ? Theme.ready : thousandths < 0 ? Theme.alert : Theme.label)
            }
            OutcomeSplitBar(tally: report.grop)
                .padding(.horizontal, 8)
                .padding(.top, 6)
            let tiles = statTiles
            if !tiles.isEmpty {
                HStack(spacing: 8) {
                    ForEach(tiles, id: \.label) { tile in
                        VStack(spacing: 2) {
                            Text(tile.label)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.label)
                            Text(tile.value)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(Theme.text)
                            Text(tile.detail)
                                .font(.caption2)
                                .foregroundStyle(Theme.label)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Theme.cardPressed, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .card()
    }

    private var statTiles: [(label: String, value: String, detail: String)] {
        var tiles: [(label: String, value: String, detail: String)] = []
        if let practices = report.practices {
            tiles.append(("Practices", "\(practices)", "\(report.grop.reps) Home to 1st"))
        }
        if let turned = report.doublePlays {
            tiles.append(("Double plays", turned.rateText, "\(turned.outs) of \(turned.reps)"))
        }
        if let steals = report.caughtStealing {
            tiles.append(("Caught stealing", steals.rateText, "\(steals.outs) of \(steals.reps)"))
        }
        return tiles
    }

    private var trend: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("By practice")
                .font(.headline)
                .foregroundStyle(Theme.text)
            Chart(report.trend) { point in
                AreaMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .foregroundStyle(Theme.chartSeries.opacity(0.10))
                LineMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .foregroundStyle(Theme.chartSeries)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Practice", point.day, unit: .day), y: .value("Ghost Out Percentage", point.rate))
                    .foregroundStyle(Theme.chartSeries)
                    .symbolSize(40)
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
            .frame(height: 150)
        }
        .padding(16)
        .card()
    }

    @ViewBuilder
    private func rows(_ heading: String, _ rows: [RepBreakdown.Row]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(heading)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.title)
                                .font(row.isDetail ? .footnote : .subheadline)
                                .foregroundStyle(row.isDetail ? Theme.label : Theme.text)
                            Spacer()
                            Text("\(row.tally.outs) of \(row.tally.reps)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(Theme.label)
                            Text(row.tally.rateText)
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.text)
                                .frame(minWidth: 48, alignment: .trailing)
                        }
                        OutcomeSplitBar(tally: row.tally, height: 5, showsKey: false)
                    }
                    .padding(.leading, row.isDetail ? 16 : 0)
                }
            }
            .padding(16)
            .card()
        }
    }
}
