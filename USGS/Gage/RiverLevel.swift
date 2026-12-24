//
//  RiverLevel.swift
//  USGS
//

import Foundation

/// How high the river stands among every past year on today's date: empty is the lowest on record, half full is typical
/// and full is the highest. The row ruler, the gage page and the report card all show this same level.
struct RiverLevel {
    /// From 0 to 1.
    let level: Double
    let typical: Double
    let recordLow: Double?
    let recordHigh: Double?

    /// Nil when there are no past years to compare with.
    init?(status: GageStatus) {
        guard let latest = status.latest, status.condition != nil,
              let percentiles = status.percentilesToday, let typical = percentiles.p50 else { return nil }
        self.typical = typical
        self.recordLow = percentiles.min
        self.recordHigh = percentiles.max

        let points: [(Double?, Double)] = [
            (percentiles.min, 0), (percentiles.p10, 0.1), (percentiles.p25, 0.25), (percentiles.p50, 0.5),
            (percentiles.p75, 0.75), (percentiles.p90, 0.9), (percentiles.max, 1),
        ]
        var anchors: [(value: Double, level: Double)] = []
        for (value, level) in points {
            if let value { anchors.append((value: value, level: level)) }
        }
        self.level = Self.level(of: latest.value, among: anchors)
    }

    private static func level(of value: Double, among anchors: [(value: Double, level: Double)]) -> Double {
        guard let lowest = anchors.first, let highest = anchors.last else { return 0.5 }
        // Without a record to measure against, sit halfway between the last known point and the end.
        if value <= lowest.value { return value == lowest.value ? lowest.level : lowest.level / 2 }
        if value >= highest.value { return value == highest.value ? highest.level : (highest.level + 1) / 2 }
        for (low, high) in zip(anchors, anchors.dropFirst()) where value <= high.value {
            let gap = high.value - low.value
            return gap > 0 ? low.level + (high.level - low.level) * (value - low.value) / gap : high.level
        }
        return highest.level
    }
}
