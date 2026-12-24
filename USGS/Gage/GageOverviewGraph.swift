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
    var height: CGFloat = 170

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedDate: Date?
    /// The part of the graph that's zoomed in on. Nil shows all of it.
    @State private var zoom: GraphWindow?
    @State private var pinch: Pinch?
    @State private var calloutSize: CGSize = .zero

    /// Above the plot, for the callout while scrubbing and the zoom controls otherwise.
    private static let topBarHeight: CGFloat = 44
    /// Room for the dot on the latest reading.
    private static let endPadding: CGFloat = 8

    /// What a pinch started from.
    private struct Pinch {
        let length: TimeInterval
        let date: Date
    }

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

    private func fullWindow(for points: [MetricPoint]) -> GraphWindow {
        guard let first = points.first, let last = points.last, last.date > first.date else {
            return GraphWindow(start: .now.addingTimeInterval(-GraphWindow.shortest), length: GraphWindow.shortest)
        }
        return GraphWindow(start: first.date, length: last.date.timeIntervalSince(first.date))
    }

    private func selectedPoint(in points: [MetricPoint], window: GraphWindow) -> MetricPoint? {
        guard let selectedDate else { return nil }
        return points.filter { window.range.contains($0.date) }
            .min(by: { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) })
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
        // Starts at the latest reading so there is never a gap between the two lines.
        let forecastLine: [MetricPoint] = forecast.isEmpty ? [] : Array(points.suffix(1)) + forecast
        let band = bandPoints(for: points) + bandPoints(for: forecast)
        let domain = yDomain(points: allPoints, band: band)
        let full = fullWindow(for: allPoints)
        let window = zoom?.limited(to: full) ?? full
        let axis = GraphTimeAxis(window: window)
        let selected = selectedPoint(in: allPoints, window: window)
        let isForecastSelected = selected.map { point in forecast.contains(point) } ?? false

        Chart {
            bandMarks(band)
            fillMarks(points, floor: domain.lowerBound)
            readingMarks(points)
            forecastMarks(forecastLine)
            nowMark(hidden: selected != nil)
            selectionMarks(selected)
        }
        // The value scale stays the same at every zoom, so a small wobble never looks like a flood.
        .chartYScale(domain: domain)
        .chartXScale(domain: window.range, range: .plotDimension(startPadding: 0, endPadding: Self.endPadding))
        .chartPlotStyle { plot in
            plot.clipped()
        }
        .chartXAxis {
            AxisMarks(values: axis.lines) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.secondary.opacity(0.25))
            }
            AxisMarks(values: axis.labels) { value in
                AxisValueLabel(anchor: .top) {
                    if let date = value.as(Date.self) {
                        Text(axis.label(for: date))
                    }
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
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    touchArea(width: plot.width, full: full)
                        .frame(width: plot.width, height: plot.height)
                        .offset(x: plot.minX, y: plot.minY)
                    if let selected, let x = proxy.position(forX: selected.date) {
                        callout(for: selected, isForecast: isForecastSelected, x: plot.minX + x, plot: plot, width: geometry.size.width)
                    }
                }
            }
        }
        .frame(height: height)
        .padding(.top, Self.topBarHeight)
        .overlay(alignment: .top) {
            let showsZoomBar = zoom != nil && selected == nil
            ZStack {
                if showsZoomBar {
                    zoomBar(for: window)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: showsZoomBar)
        }
        .sensoryFeedback(.selection, trigger: selected?.date)
        .accessibilityLabel("\(status.kind.displayName), past \(options.days == 1 ? "day" : "\(options.days) days")\(status.outlook.map { ". \($0.sentence)" } ?? "")")
        .accessibilityZoomAction { action in
            let factor = action.direction == .zoomIn ? 0.5 : 2
            let zoomed = window.zoomed(toLength: window.length * factor, keeping: window.date(at: 0.5), at: 0.5, within: full)
            zoom = zoomed.length < full.length ? zoomed : nil
        }
    }

    // MARK: Touch

    /// With the whole graph showing there's nowhere to scroll, so a drag scrubs. Zoomed in, a drag scrolls, and touching
    /// and holding first scrubs. Holding works the same way at every zoom.
    private func touchArea(width: CGFloat, full: GraphWindow) -> some View {
        let timeWidth = max(width - Self.endPadding, 1)

        func fraction(_ x: CGFloat) -> Double {
            Double(min(max(x / timeWidth, 0), 1))
        }

        /// Read at the time of the touch, since several can arrive before the graph redraws.
        func current() -> GraphWindow {
            zoom?.limited(to: full) ?? full
        }

        return Color.clear
            .contentShape(Rectangle())
            .gesture(GraphPanGesture { phase in
                guard pinch == nil else { return }
                switch phase {
                case .changed(let x, let change):
                    if zoom == nil {
                        selectedDate = current().date(at: fraction(x))
                    } else {
                        let window = current()
                        zoom = window.shifted(by: -Double(change / timeWidth) * window.length).limited(to: full)
                    }
                case .ended(let velocity):
                    selectedDate = nil
                    guard zoom != nil, !reduceMotion, abs(velocity) > 50 else { return }
                    // Carries on at the finger's speed and slows to a stop.
                    let distance = Double(velocity / timeWidth) * 0.21
                    withAnimation(.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.6)) {
                        let window = current()
                        zoom = window.shifted(by: -distance * window.length).limited(to: full)
                    }
                }
            })
            .gesture(GraphPinchGesture { phase in
                switch phase {
                case .began(let x):
                    selectedDate = nil
                    pinch = Pinch(length: current().length, date: current().date(at: fraction(x)))
                case .changed(let x, let scale):
                    guard let pinch, scale > 0 else { return }
                    zoom = current().zoomed(toLength: pinch.length / Double(scale), keeping: pinch.date, at: fraction(x), within: full)
                case .ended:
                    pinch = nil
                    // Close enough to the whole graph to mean it.
                    if current().length > full.length * 0.95 {
                        withAnimation(.snappy) { zoom = nil }
                    }
                }
            })
            .gesture(GraphHoldGesture { x in
                guard pinch == nil else { return }
                selectedDate = x.map { current().date(at: fraction($0)) }
            })
            .accessibilityHidden(true)
    }

    // MARK: Above the plot

    /// The hours on the axis don't say which day they're in, so the dates are here.
    private func zoomBar(for window: GraphWindow) -> some View {
        HStack(spacing: 8) {
            Text((window.start..<window.end).formatted(.interval.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Button {
                withAnimation(.snappy) { zoom = nil }
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show full graph")
        }
        .frame(height: Self.topBarHeight)
    }

    /// Drawn over the chart rather than in it, where the plot's edges would cut it off.
    private func callout(for point: MetricPoint, isForecast: Bool, x: CGFloat, plot: CGRect, width: CGFloat) -> some View {
        let half = calloutSize.width / 2
        return SelectionCallout(kind: status.kind, point: point, isForecast: isForecast)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { calloutSize = $0 }
            .position(x: max(half, min(x, width - half)), y: plot.minY - 4 - calloutSize.height / 2)
            .allowsHitTesting(false)
    }

    // MARK: Marks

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
    private func selectionMarks(_ selected: MetricPoint?) -> some ChartContent {
        if let selected {
            RuleMark(x: .value("Selected", selected.date))
                .foregroundStyle(Color.secondary.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1))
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
    let location = Location.sampleWithForecast
    GageOverviewGraph(status: location.status(forCode: "00060", statistics: .sample)!)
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
