//
//  GageStatus.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import Foundation
import USGSShared

enum GageTrend {
    case steady, risingSlowly, risingFast, fallingSlowly, fallingFast

    var label: String {
        switch self {
        case .steady: "Steady"
        case .risingSlowly: "Rising slowly"
        case .risingFast: "Rising fast"
        case .fallingSlowly: "Falling slowly"
        case .fallingFast: "Falling fast"
        }
    }

    var symbol: String {
        switch self {
        case .steady: "arrow.right"
        case .risingSlowly: "arrow.up.right"
        case .risingFast: "arrow.up"
        case .fallingSlowly: "arrow.down.right"
        case .fallingFast: "arrow.down"
        }
    }
}

struct GageStatus {
    let kind: MetricKind
    let points: [MetricPoint]
    let latest: MetricPoint?
    let trend: GageTrend?
    let condition: GageCondition?
    let percentilesToday: DailyPercentiles?
    let yearsOfRecord: ClosedRange<Int>?
    let forecast: [MetricPoint]
    let outlook: ForecastOutlook?
    private let statistics: DailyStatistics?

    init(metric: LocationDataMetric, statistics: DailyStatistics?, forecast: [MetricPoint] = []) {
        let kind = metric.kind
        let points = metric.points
        let latest = points.last

        self.kind = kind
        self.points = points
        self.latest = latest
        self.statistics = statistics
        self.forecast = forecast
        self.outlook = latest.flatMap { ForecastOutlook(latest: $0, forecast: forecast, kind: kind) }
        self.yearsOfRecord = statistics?.yearsOfRecord[kind.code]
        self.trend = latest.flatMap { Self.trend(points: points, latest: $0, thresholds: kind.trendThresholds) }

        if let latest, let percentiles = statistics?.percentiles(for: kind.code, on: latest.date)?.converted(kind.convert) {
            self.percentilesToday = percentiles
            self.condition = Self.condition(for: latest.value, percentiles: percentiles)
        } else {
            self.percentilesToday = nil
            self.condition = nil
        }
    }

    var conditionLabel: String? {
        condition?.label(for: kind.wording)
    }

    var isStale: Bool {
        guard let latest else { return true }
        return Date.now.timeIntervalSince(latest.date) > GageTheme.staleReadingInterval
    }

    func normalRange(on date: Date) -> ClosedRange<Double>? {
        guard let percentiles = statistics?.percentiles(for: kind.code, on: date)?.converted(kind.convert),
              let low = percentiles.p25, let high = percentiles.p75, low <= high else { return nil }
        return low...high
    }

    static func condition(for value: Double, percentiles: DailyPercentiles) -> GageCondition? {
        guard let p25 = percentiles.p25, let p75 = percentiles.p75 else { return nil }
        if value < p25 {
            if let p10 = percentiles.p10, value < p10 { return .muchBelow }
            return .below
        }
        if value > p75 {
            if let p90 = percentiles.p90, value > p90 { return .muchAbove }
            return .above
        }
        return .normal
    }

    static func trend(points: [MetricPoint], latest: MetricPoint, thresholds: MetricKind.TrendThresholds) -> GageTrend? {
        let target = latest.date.addingTimeInterval(-3 * 60 * 60)
        guard let earlier = points.min(by: { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }),
              abs(earlier.date.timeIntervalSince(target)) < 90 * 60,
              earlier.date < latest.date else { return nil }

        let change: Double
        let steady: Double
        let fast: Double
        switch thresholds {
        case .relative(let s, let f):
            guard abs(earlier.value) > 0.0001 else {
                return latest.value == earlier.value ? .steady : (latest.value > earlier.value ? .risingSlowly : .fallingSlowly)
            }
            change = (latest.value - earlier.value) / abs(earlier.value)
            steady = s
            fast = f
        case .absolute(let s, let f):
            change = latest.value - earlier.value
            steady = s
            fast = f
        }

        if abs(change) < steady { return .steady }
        if change > 0 { return change >= fast ? .risingFast : .risingSlowly }
        return change <= -fast ? .fallingFast : .fallingSlowly
    }
}

extension Location {
    func status(forCode code: String?, statistics: DailyStatistics?, includesForecast: Bool = true) -> GageStatus? {
        guard let code, let metric = metrics.first(where: { $0.descriptor.code == code }) else { return nil }
        let forecast = includesForecast ? upcomingForecast(forCode: code, latest: metric.latestPoint) : []
        return GageStatus(metric: metric, statistics: statistics, forecast: forecast)
    }
}
