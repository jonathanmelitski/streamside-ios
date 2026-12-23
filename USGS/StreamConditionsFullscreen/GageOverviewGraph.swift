//
//  GageOverviewGraph.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import Charts
import USGSShared

struct GageOverviewGraph: View {
    let status: GageStatus
    var options = GraphOptions()
    /// Pass nil to leave the forecast button out.
    var forecastToggle: Binding<Bool>? = nil

    @State private var selectedDate: Date?

    private struct BandPoint: Identifiable {
        var id: Date { date }
        let date: Date
        let range: ClosedRange<Double>
    }

    private var visiblePoints: [MetricPoint] {
        guard let latest = status.points.last else { return [] }
        let start = latest.date.addingTimeInterval(-Double(options.days) * 24 * 60 * 60)
        return status.points.filter { $0.date >= start }
    }

    /// Limited to the same length as the history so the forecast never takes over a short graph.
    private var visibleForecast: [MetricPoint] {
        let end = Date.now.addingTimeInterval(Double(options.days) * 24 * 60 * 60)
        return status.forecast.filter { $0.date <= end }
    }

    /// Joins the forecast to the latest reading, unless the reading is too old for the line to mean anything.
    private func forecastLine(_ forecast: [MetricPoint]) -> [MetricPoint] {
        guard let latest = status.latest, let first = forecast.first,
              first.date.timeIntervalSince(latest.date) < 12 * 60 * 60 else { return forecast }
        return [latest] + forecast
    }

    private func bandPoints(for points: [MetricPoint]) -> [BandPoint] {
        guard options.showsNormalRange else { return [] }
        let stride = max(1, points.count / 60)
        var result: [BandPoint] = []
        for (index, point) in points.enumerated() where index % stride == 0 || index == points.count - 1 {
            if let range = status.normalRange(on: point.date) {
                result.append(BandPoint(date: point.date, range: range))
            }
        }
        return result
    }

    private func selectedPoint(in points: [MetricPoint]) -> MetricPoint? {
        guard let selectedDate else { return nil }
        return points.min(by: { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) })
    }

    private func yDomain(points: [MetricPoint], band: [BandPoint]) -> ClosedRange<Double> {
        let values = points.map(\.value) + band.flatMap { [$0.range.lowerBound, $0.range.upperBound] }
        guard var low = values.min(), let high = values.max() else { return 0...1 }
        if options.startsAtZero {
            low = min(low, 0)
        }
        let padding = max((high - low) * 0.12, 0.01)
        let lower = options.startsAtZero ? low : (low >= 0 ? max(0, low - padding) : low - padding)
        return lower...(high + padding)
    }

    private var lineColor: Color {
        options.color?.toSwiftUIColor ?? .accentColor
    }

    private var nowColor: Color {
        status.condition?.color ?? lineColor
    }

    var body: some View {
        let points = visiblePoints
        let forecast = visibleForecast
        let allPoints = points + forecast
        let band = bandPoints(for: points) + bandPoints(for: forecast)
        let domain = yDomain(points: allPoints, band: band)
        let selected = selectedPoint(in: allPoints)
        let isForecastSelected = selected.map { point in forecast.contains(point) } ?? false
        let visibleDays = forecast.last.map { Double(options.days) + $0.date.timeIntervalSinceNow / (24 * 60 * 60) } ?? Double(options.days)

        Chart {
            bandMarks(band)
            fillMarks(points, floor: domain.lowerBound)
            readingMarks(points)
            forecastMarks(forecastLine(forecast))
            nowMark(hidden: selected != nil)
            selectionMarks(selected, isForecast: isForecastSelected)
        }
        .chartYScale(domain: domain)
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            if visibleDays <= 2 {
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.secondary.opacity(0.25))
                    AxisValueLabel(format: .dateTime.hour())
                }
            } else if visibleDays > 8 {
                AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.secondary.opacity(0.25))
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                }
            } else {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.secondary.opacity(0.25))
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.secondary.opacity(0.25))
                AxisValueLabel()
            }
        }
        .frame(height: 170)
        .padding(.top, 36)
        .sensoryFeedback(.selection, trigger: selected?.date)
        .accessibilityLabel("\(status.kind.displayName), past \(options.days == 1 ? "day" : "\(options.days) days")\(status.outlook.map { ". \($0.sentence)" } ?? "")")
        .overlay(alignment: .topTrailing) {
            // The selection callout uses this space while scrubbing.
            if let forecastToggle {
                ForecastToggle(isOn: forecastToggle)
                    .opacity(selected == nil ? 1 : 0)
            }
        }
    }

    @ChartContentBuilder
    private func bandMarks(_ band: [BandPoint]) -> some ChartContent {
        ForEach(band) { point in
            AreaMark(x: .value("Date", point.date),
                     yStart: .value("Normal low", point.range.lowerBound),
                     yEnd: .value("Normal high", point.range.upperBound),
                     series: .value("Series", "Normal"))
            .foregroundStyle(Color.green.opacity(0.14))
            .interpolationMethod(.catmullRom)
        }
    }

    @ChartContentBuilder
    private func fillMarks(_ points: [MetricPoint], floor: Double) -> some ChartContent {
        if options.fillsArea {
            ForEach(points) { point in
                AreaMark(x: .value("Date", point.date),
                         yStart: .value("Floor", floor),
                         yEnd: .value(status.kind.displayName, point.value),
                         series: .value("Series", "Fill"))
                .foregroundStyle(LinearGradient(colors: [lineColor.opacity(0.3), lineColor.opacity(0.02)],
                                                startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.catmullRom)
            }
        }
    }

    @ChartContentBuilder
    private func readingMarks(_ points: [MetricPoint]) -> some ChartContent {
        ForEach(points) { point in
            LineMark(x: .value("Date", point.date),
                     y: .value(status.kind.displayName, point.value),
                     series: .value("Series", "Reading"))
            .foregroundStyle(lineColor)
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.catmullRom)
        }
    }

    @ChartContentBuilder
    private func forecastMarks(_ points: [MetricPoint]) -> some ChartContent {
        ForEach(points) { point in
            LineMark(x: .value("Date", point.date),
                     y: .value(status.kind.displayName, point.value),
                     series: .value("Series", "Forecast"))
            .foregroundStyle(lineColor.opacity(0.7))
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [2, 6]))
            .interpolationMethod(.monotone)
        }
    }

    @ChartContentBuilder
    private func nowMark(hidden: Bool) -> some ChartContent {
        if let latest = status.latest, !hidden {
            PointMark(x: .value("Date", latest.date), y: .value(status.kind.displayName, latest.value))
                .symbol {
                    Circle()
                        .fill(nowColor)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 2.5))
                }
        }
    }

    @ChartContentBuilder
    private func selectionMarks(_ selected: MetricPoint?, isForecast: Bool) -> some ChartContent {
        if let selected {
            RuleMark(x: .value("Selected", selected.date))
                .foregroundStyle(Color.secondary.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    SelectionCallout(kind: status.kind, point: selected, isForecast: isForecast)
                }
            PointMark(x: .value("Date", selected.date), y: .value(status.kind.displayName, selected.value))
                .foregroundStyle(lineColor)
                .symbolSize(60)
        }
    }
}

private struct SelectionCallout: View {
    let kind: MetricKind
    let point: MetricPoint
    let isForecast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(kind.formatWithUnit(point.value))
                .font(.headline)
                .monospacedDigit()
            Text((isForecast ? "Forecast, " : "") + point.date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(uiColor: .separator).opacity(0.5), lineWidth: 0.5)
        }
    }
}

#Preview("Forecast") {
    @Previewable @State var showsForecast = true
    let location = Location.sampleWithForecast
    GageOverviewGraph(status: location.status(forCode: "00060", statistics: .sample, includesForecast: showsForecast)!,
                      forecastToggle: $showsForecast)
        .padding()
}

#Preview {
    let metric = Location.sampleData.metrics.first(where: { $0.descriptor.code == "00060" })!
    VStack(spacing: 32) {
        GageOverviewGraph(status: GageStatus(metric: metric, statistics: .sample))
        GageOverviewGraph(status: GageStatus(metric: metric, statistics: .sample),
                          options: GraphOptions(days: 2, showsNormalRange: false,
                                                color: CodableColor(red: 0.9, green: 0.45, blue: 0.1, alpha: 1),
                                                fillsArea: true, startsAtZero: true))
    }
    .padding()
}
