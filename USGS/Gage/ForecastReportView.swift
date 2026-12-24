//
//  ForecastReportView.swift
//  USGS
//

import SwiftUI
import Charts
import USGSShared

extension ForecastOutlook {
    func headline(for kind: MetricKind) -> String {
        let value = kind.formatWithUnit(point.value)
        return switch direction {
        case .peak: "Peaks at \(value)"
        case .rise: "Rises to \(value)"
        case .fall: "Falls to \(value)"
        case .steady: "Holds steady"
        }
    }

    var timing: String {
        let date = point.date.formatted(.dateTime.weekday(.wide).hour())
        return direction == .steady ? "Through \(date)" : date
    }
}

/// What the river does next, and when. The forecast is the surface of the water.
struct ForecastReportView: View {
    let location: Location
    let status: GageStatus
    let outlook: ForecastOutlook

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var dailyHighs: [(date: Date, value: Double)] {
        let days = Dictionary(grouping: status.forecast.filter { $0.date > .now }, by: { Calendar.current.startOfDay(for: $0.date) })
        return days
            .compactMap { day, points in points.map(\.value).max().map { (date: day, value: $0) } }
            .sorted(by: { $0.date < $1.date })
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        let latest = status.latest?.date ?? .now
        let points = status.points.filter { $0.date > latest.addingTimeInterval(-24 * 60 * 60) } + status.forecast.filter { $0.date > latest }
        let curve = RiverTimeline(points: points, kind: status.kind)

        ReportPage(tone: .forecast, place: location.displayTitle, surface: curve.surface) {
            VStack(alignment: .leading, spacing: 4) {
                Text(outlook.headline(for: status.kind))
                    .font(.largeTitle.bold())
                Text(outlook.timing)
                    .font(.title2.weight(.semibold))
                    .opacity(0.85)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        } labels: { size in
            picture(of: curve, in: size)
        } facts: {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(status.kind.unit.isEmpty ? "Daily highs" : "Daily highs, \(status.kind.unit)")
                        .font(.subheadline.weight(.semibold))
                    let layout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                    layout {
                        ForEach(dailyHighs, id: \.date) { day in
                            ReportFigure(label: day.date.formatted(.dateTime.weekday(.abbreviated)),
                                         value: status.kind.format(day.value))
                                .lineLimit(1)
                        }
                    }
                }
                Text("National Weather Service")
                    .font(.footnote)
                    .opacity(0.8)
            }
        }
    }

    private struct Marker: Identifiable {
        let date: Date
        let text: String
        let x: Double
        let isMain: Bool

        var id: Date { date }
    }

    /// The headline's point first, then now, then up to three other highs and lows, leaving out any that would overlap.
    private func markers(for timeline: RiverTimeline) -> [Marker] {
        var candidates: [Marker] = []
        if outlook.direction != .steady {
            candidates.append(Marker(date: outlook.point.date, text: status.kind.formatWithUnit(outlook.point.value),
                                     x: timeline.position(of: outlook.point.date), isMain: true))
        }
        if let latest = status.latest {
            candidates.append(Marker(date: latest.date, text: "Now \(status.kind.formatWithUnit(latest.value))",
                                     x: timeline.position(of: latest.date), isMain: false))
        }
        for turn in status.forecastTurns.prefix(3) {
            candidates.append(Marker(date: turn.date, text: status.kind.formatWithUnit(turn.value),
                                     x: timeline.position(of: turn.date), isMain: false))
        }

        var shown: [Marker] = []
        for marker in candidates where shown.allSatisfy({ abs($0.x - marker.x) > 0.32 }) {
            shown.append(marker)
        }
        return shown
    }

    private func picture(of timeline: RiverTimeline, in size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(markers(for: timeline)) { marker in
                RiverMarker(text: marker.text, x: marker.x, surface: timeline.surface, size: size, isMain: marker.isMain)
            }
            RiverDays(timeline: timeline, size: size)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

#Preview("Forecast report") {
    let location = Location.sampleWithForecast
    let status = location.statuses.first(where: { $0.outlook != nil })!
    ForecastReportView(location: location, status: status, outlook: status.outlook!)
}

#Preview("Largest text") {
    let location = Location.sampleWithForecast
    let status = location.statuses.first(where: { $0.outlook != nil })!
    ForecastReportView(location: location, status: status, outlook: status.outlook!)
        .dynamicTypeSize(.accessibility5)
}
