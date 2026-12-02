import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

/// A report to send to parents, a player or a club director: one small card (ReportCard) with a
/// one-line message under it. Just the headline, the out | safe | error split, and the takeaway.
struct PracticeReport {
    /// "SC Heat 9U"
    let title: String
    /// "Mon, Nov 30" or "Last 30 days"
    let when: String
    let intensity: IntensityBucket
    let grop: RepTally
    var change: TeamProgress.Change?
    var doublePlays: RepTally?
    var caughtStealing: RepTally?
    var positions: [RepBreakdown.Row] = []

    var subject: String { "\(title) · \(when)" }

    /// The message under the image: "SC Heat 9U · Last 30 days · Routine: Ghost Out Percentage .733 (+.053)"
    var text: String {
        "\(title) · \(when) · \(intensity.title): Ghost Out Percentage \(grop.rateText)"
            + (change.map { " (\(TeamProgress.deltaText($0.delta)))" } ?? "")
    }

    /// Fewer reps than this at a position is too few to call it best or needing work
    static let takeawayMinimum = 3

    /// The best position and the one to work on, when at least two have enough reps and they differ
    var takeaway: (best: RepBreakdown.Row, workOn: RepBreakdown.Row)? {
        let rated = positions.filter { $0.tally.reps >= Self.takeawayMinimum && $0.tally.outRate != nil }
        guard let best = rated.max(by: { $0.tally.outRate! < $1.tally.outRate! }),
              let workOn = rated.min(by: { $0.tally.outRate! < $1.tally.outRate! }),
              best.tally.outRate! > workOn.tally.outRate! else { return nil }
        return (best, workOn)
    }

    /// "Double plays .643 · Caught stealing .711"
    var extras: String? {
        let parts = [doublePlays.map { "Double plays \($0.rateText)" }, caughtStealing.map { "Caught stealing \($0.rateText)" }]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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

/// The shared image: a small card that reads at a glance
struct ReportCard: View {
    let report: PracticeReport

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 3) {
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

            VStack(spacing: 2) {
                Text(report.grop.rateText)
                    .font(.system(size: 56, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                Text("GHOST OUT PERCENTAGE")
                    .font(.caption2.weight(.bold))
                    .tracking(1.5)
                    .foregroundStyle(Theme.label)
                if let change = report.change {
                    let thousandths = Int((change.delta * 1000).rounded())
                    Text(TeamProgress.deltaText(change.delta) + " " + change.comparedWith)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(thousandths > 0 ? Theme.ready : thousandths < 0 ? Theme.alert : Theme.label)
                        .padding(.top, 4)
                }
            }

            OutcomeSplitBar(tally: report.grop)

            if let takeaway = report.takeaway {
                HStack(spacing: 8) {
                    takeawayTile("Best", takeaway.best)
                    takeawayTile("Work on", takeaway.workOn)
                }
            }

            if let extras = report.extras {
                Text(extras)
                    .font(.footnote)
                    .foregroundStyle(Theme.label)
            }
        }
        .padding(20)
        .frame(width: 340)
        .background(Theme.card)
        .environment(\.colorScheme, .dark)
    }

    private func takeawayTile(_ label: String, _ row: RepBreakdown.Row) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.label)
            Text(row.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(row.tally.rateText)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Theme.cardPressed, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
