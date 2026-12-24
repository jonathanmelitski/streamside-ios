//
//  StreamForecast.swift
//  USGS
//

import Foundation

/// An official National Weather Service river forecast, keyed by USGS parameter code.
public struct StreamForecast: Codable, Hashable, Sendable {
    public let series: [String: [MetricPoint]]

    public init(series: [String: [MetricPoint]]) {
        self.series = series
    }
}

/// Response of the NWPS `/gauges/{id}/stageflow/forecast` endpoint. A gage without a forecast returns an empty `data` array.
struct NWPSStageFlow: Decodable {
    struct Datum: Decodable {
        let validTime: Date
        let primary: Double?
        let secondary: Double?
    }

    let primaryName: String
    let primaryUnits: String
    let secondaryName: String
    let secondaryUnits: String
    let data: [Datum]

    var forecast: StreamForecast? {
        var series: [String: [MetricPoint]] = [:]
        add(\.primary, name: primaryName, units: primaryUnits, to: &series)
        add(\.secondary, name: secondaryName, units: secondaryUnits, to: &series)
        return series.isEmpty ? nil : StreamForecast(series: series)
    }

    private func add(_ value: KeyPath<Datum, Double?>, name: String, units: String, to series: inout [String: [MetricPoint]]) {
        let code: String
        let scale: Double
        switch (name.lowercased(), units.lowercased()) {
        case ("stage", "ft"): (code, scale) = ("00065", 1)
        case ("flow", "kcfs"): (code, scale) = ("00060", 1000)
        case ("flow", "cfs"): (code, scale) = ("00060", 1)
        default: return
        }
        // NWPS marks missing values with -999 or -9999.
        let points = data
            .compactMap { datum in
                datum[keyPath: value].flatMap { $0 > -999 ? MetricPoint(date: datum.validTime, value: $0 * scale) : nil }
            }
            .sorted(by: { $0.date < $1.date })
        if !points.isEmpty {
            series[code] = points
        }
    }
}

/// What the forecast says will happen next, relative to the latest reading.
public struct ForecastOutlook: Hashable, Sendable {
    public enum Direction: Sendable {
        case peak, rise, fall, steady
    }

    public let direction: Direction
    public let point: MetricPoint
    private let valueText: String

    public init?(latest: MetricPoint, forecast: [MetricPoint], kind: MetricKind) {
        let forecast = forecast.filter { $0.date > .now }
        guard let last = forecast.last,
              let high = forecast.map(\.value).max(),
              let low = forecast.map(\.value).min() else { return nil }

        let threshold: Double
        switch kind.trendThresholds {
        case .relative(_, let fast): threshold = abs(latest.value) * fast
        case .absolute(_, let fast): threshold = fast
        }

        if high - latest.value > threshold, let point = forecast.first(where: { $0.value == high }) {
            self.direction = last.value < high ? .peak : .rise
            self.point = point
        } else if latest.value - low > threshold, let point = forecast.first(where: { $0.value == low }) {
            self.direction = .fall
            self.point = point
        } else {
            self.direction = .steady
            self.point = last
        }
        self.valueText = kind.formatWithUnit(self.point.value)
    }

    public var symbol: String {
        switch direction {
        case .peak, .rise: "arrow.up.right"
        case .fall: "arrow.down.right"
        case .steady: "arrow.right"
        }
    }

    public var sentence: String {
        let time = point.date.formatted(dayFormat.hour())
        return switch direction {
        case .peak: "Forecast to peak at \(valueText) \(time)"
        case .rise: "Forecast to reach \(valueText) by \(time)"
        case .fall: "Forecast to fall to \(valueText) by \(time)"
        case .steady: "Forecast to hold steady"
        }
    }

    public var shortText: String {
        let day = point.date.formatted(dayFormat)
        return switch direction {
        case .peak: "Peak \(valueText) \(day)"
        case .rise: "\(valueText) by \(day)"
        case .fall: "\(valueText) by \(day)"
        case .steady: "Holding steady"
        }
    }

    private var dayFormat: Date.FormatStyle {
        // A weekday alone is ambiguous once the forecast runs close to a week out.
        point.date.timeIntervalSinceNow > 6 * 24 * 60 * 60
            ? .dateTime.month(.abbreviated).day()
            : .dateTime.weekday(.abbreviated)
    }
}

extension Location {
    /// Forecast points after the latest reading, so the two always meet. Empty when there is no forecast, when all of it
    /// has passed, or when the reading is too old for the forecast to continue from it.
    public func upcomingForecast(forCode code: String?, latest: MetricPoint?) -> [MetricPoint] {
        guard let code, let latest, let points = forecast?.series[code],
              Date.now.timeIntervalSince(latest.date) < 12 * 60 * 60,
              let last = points.last, last.date > .now else { return [] }
        return points.filter { $0.date > latest.date }
    }

    public func hasForecast(forCode code: String?) -> Bool {
        guard let code, forecast?.series[code] != nil, let metric = metrics.first(where: { $0.descriptor.code == code }) else { return false }
        return !upcomingForecast(forCode: code, latest: metric.latestPoint).isEmpty
    }

    public var hasForecast: Bool {
        (forecast?.series.keys.map { $0 } ?? []).contains(where: { hasForecast(forCode: $0) })
    }

    /// Sample readings shifted to end now, followed by a made-up forecast, for previews.
    public static var sampleWithForecast: Location {
        let sample = Location.sampleData
        let latest = sample.metrics.compactMap(\.latestPoint?.date).max() ?? .now
        let shift = Date.now.timeIntervalSince(latest)
        let metrics = sample.metrics.map { metric in
            LocationDataMetric(descriptor: metric.descriptor, value: metric.value.map {
                LocationDataMetricValue(value: $0.value, date: $0.date.addingTimeInterval(shift))
            })
        }
        var location = Location(name: sample.name, id: sample.id, location: sample.location, metrics: metrics)
        let multipliers = [1.0, 1.05, 1.2, 1.5, 1.8, 1.9, 1.75, 1.55, 1.4, 1.3, 1.2, 1.15]
        var series: [String: [MetricPoint]] = [:]
        for metric in metrics where ["00060", "00065"].contains(metric.descriptor.code) {
            guard let value = metric.latestPoint?.value else { continue }
            series[metric.descriptor.code] = multipliers.enumerated().map { index, multiplier in
                MetricPoint(date: .now.addingTimeInterval(Double(index + 1) * 6 * 60 * 60), value: value * multiplier)
            }
        }
        location.statistics = .sample
        location.fetchedAt = .now
        location.forecast = StreamForecast(series: series)
        return location
    }
}
