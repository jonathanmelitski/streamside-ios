//
//  RiverReportCardView.swift
//  USGS
//

import SwiftUI
import Charts
import USGSShared

/// The state of the whole river. The most important reading tells the story, its past week against what's typical is the
/// evidence, and every other reading is there with how it compares.
struct RiverReportCardView: View {
    let location: Location
    let lead: GageStatus
    let comparison: GageStatus.Comparison

    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 72

    var body: some View {
        let timeline = Self.timeline(for: lead)

        ReportPage(tone: .reportCard(lead.condition ?? .normal), place: location.displayTitle, surface: timeline.surface) {
            VStack(alignment: .leading, spacing: 0) {
                Text(comparison.amount)
                    .font(.system(size: amountSize, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let phrase = comparison.phrase {
                    Text(phrase)
                        .font(.title2.bold())
                }
                Text(comparison.date)
                    .font(.title3)
                    .opacity(0.85)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(lead.conditionLabel ?? "")
        } labels: { size in
            evidence(on: timeline, in: size)
        } facts: {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(location.statuses, id: \.kind.code) { status in
                    ReportReading(status: status)
                }
            }
        }
    }

    private static func timeline(for status: GageStatus) -> RiverTimeline {
        let dates = [status.points.first?.date, status.latest?.date].compactMap { $0 }
        let normal = dates.flatMap { date -> [Double] in
            guard let range = status.normalRange(on: date) else { return [] }
            return [range.lowerBound, range.upperBound]
        }
        return RiverTimeline(points: status.points, alongside: normal, kind: status.kind)
    }

    private struct NormalPoint {
        let x: CGFloat
        let low: CGFloat
        let typical: CGFloat
        let high: CGFloat
    }

    private func evidence(on timeline: RiverTimeline, in size: CGSize) -> some View {
        var normal: [NormalPoint] = []
        for step in 0...7 {
            let position = Double(step) / 7
            let date = timeline.date(at: position)
            guard let range = lead.normalRange(on: date), let typical = lead.typical(on: date) else { continue }
            normal.append(NormalPoint(x: size.width * CGFloat(position),
                                      low: RiverSurface.y(ofLevel: timeline.level(of: range.lowerBound), in: size.height),
                                      typical: RiverSurface.y(ofLevel: timeline.level(of: typical), in: size.height),
                                      high: RiverSurface.y(ofLevel: timeline.level(of: range.upperBound), in: size.height)))
        }

        return ZStack(alignment: .topLeading) {
            Path { path in
                guard normal.count > 1 else { return }
                path.addLines(normal.map { CGPoint(x: $0.x, y: $0.high) })
                for point in normal.reversed() {
                    path.addLine(to: CGPoint(x: point.x, y: point.low))
                }
                path.closeSubpath()
            }
            .fill(.white.opacity(0.16))
            Path { path in
                path.addLines(normal.map { CGPoint(x: $0.x, y: $0.typical) })
            }
            .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))

            if let first = normal.first, let typical = lead.percentilesToday?.p50 {
                Text("Typical \(lead.kind.formatWithUnit(typical))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .padding(.leading, GageTheme.horizontalPadding)
                    .padding(.bottom, 6)
                    // Clear of the band when it's thin, on the line when it isn't.
                    .frame(height: max(24, first.typical - first.high < 28 ? first.high : first.typical), alignment: .bottom)
            }
            if let latest = lead.latest {
                RiverMarker(text: "Now \(lead.kind.formatWithUnit(latest.value))", x: 1, surface: timeline.surface, size: size, isMain: true)
            }
            RiverDays(timeline: timeline, size: size)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// One reading's line in the report: where it stands, what it is, and how that compares.
private struct ReportReading: View {
    let status: GageStatus

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(status.kind.displayName)
                    .font(.headline)
                if let detail = status.comparison?.headline ?? status.trend?.label {
                    Text(detail)
                        .font(.subheadline)
                        .opacity(0.8)
                }
            }
            Spacer(minLength: 8)
            if let latest = status.latest {
                Text(status.kind.formatWithUnit(latest.value))
                    .font(.headline)
                    .monospacedDigit()
            }
        }
        .padding(.leading, 20)
        .overlay(alignment: .leading) {
            if let river = RiverLevel(status: status), let condition = status.condition {
                RiverRuler(river: river, condition: condition, isOnColor: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(status.conditionLabel ?? "")
    }
}

@MainActor
private func previewReport(typical: Double? = nil) -> some View {
    var location = Location.sampleData
    if let typical {
        let percentiles = DailyPercentiles.preview(typical: typical)
        let days = Dictionary(uniqueKeysWithValues: (1...12).flatMap { month in
            (1...31).map { (MonthDay(month: month, day: $0), percentiles) }
        })
        location.statistics = DailyStatistics(byParameter: ["00060": days], yearsOfRecord: ["00060": 1988...2026])
    } else {
        location.statistics = .sample
    }
    let lead = location.statuses.first(where: { $0.comparison != nil })!
    return RiverReportCardView(location: location, lead: lead, comparison: lead.comparison!)
}

#Preview("Sample") {
    previewReport()
}

#Preview("High") {
    previewReport(typical: 100)
}

#Preview("Low") {
    previewReport(typical: 50_000)
}

#Preview("Largest text") {
    previewReport(typical: 100)
        .dynamicTypeSize(.accessibility5)
}
