//
//  DailyStatistics.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import Foundation

public struct MonthDay: Hashable, Sendable {
    public let month: Int
    public let day: Int

    public init(month: Int, day: Int) {
        self.month = month
        self.day = day
    }

    var key: String {
        "\(month)-\(day)"
    }

    init?(key: String) {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        self.init(month: parts[0], day: parts[1])
    }

    public init(date: Date, calendar: Calendar = .current) {
        let components = calendar.dateComponents([.month, .day], from: date)
        self.month = components.month ?? 1
        self.day = components.day ?? 1
    }
}

public struct DailyPercentiles: Codable, Hashable, Sendable {
    public let p10: Double?
    public let p25: Double?
    public let p50: Double?
    public let p75: Double?
    public let p90: Double?
    /// The lowest and highest on record for the date. Missing from statistics saved by earlier versions.
    public let min: Double?
    public let max: Double?
    let count: Int

    public func converted(_ transform: (Double) -> Double) -> DailyPercentiles {
        DailyPercentiles(p10: p10.map(transform), p25: p25.map(transform), p50: p50.map(transform),
                         p75: p75.map(transform), p90: p90.map(transform),
                         min: min.map(transform), max: max.map(transform), count: count)
    }
}

extension DailyPercentiles {
    public static func preview(typical: Double) -> DailyPercentiles {
        DailyPercentiles(p10: typical * 0.4, p25: typical * 0.7, p50: typical, p75: typical * 1.5, p90: typical * 2.4,
                         min: typical * 0.2, max: typical * 80, count: 38)
    }
}

public struct DailyStatistics: Codable, Hashable, Sendable {
    public let byParameter: [String: [MonthDay: DailyPercentiles]]
    public let yearsOfRecord: [String: ClosedRange<Int>]

    public static let empty = DailyStatistics(byParameter: [:], yearsOfRecord: [:])

    public init(byParameter: [String: [MonthDay: DailyPercentiles]], yearsOfRecord: [String: ClosedRange<Int>]) {
        self.byParameter = byParameter
        self.yearsOfRecord = yearsOfRecord
    }

    private enum CodingKeys: String, CodingKey {
        case byParameter, yearsOfRecord
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let encoded = try container.decode([String: [String: DailyPercentiles]].self, forKey: .byParameter)
        self.byParameter = encoded.mapValues { days in
            Dictionary(uniqueKeysWithValues: days.compactMap { key, value in
                MonthDay(key: key).map { ($0, value) }
            })
        }
        self.yearsOfRecord = (try container.decodeIfPresent([String: ClosedRange<Int>].self, forKey: .yearsOfRecord)) ?? [:]
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(byParameter.mapValues { days in
            Dictionary(uniqueKeysWithValues: days.map { ($0.key.key, $0.value) })
        }, forKey: .byParameter)
        try container.encode(yearsOfRecord, forKey: .yearsOfRecord)
    }

    public var hasRecords: Bool {
        byParameter.values.contains { days in days.values.contains { $0.max != nil } }
    }

    public func percentiles(for code: String, on date: Date) -> DailyPercentiles? {
        byParameter[code]?[MonthDay(date: date)]
    }

    public static func parseRDB(_ text: String) -> DailyStatistics {
        var columns: [String: Int] = [:]
        var sawFormatLine = false
        var byParameter: [String: [MonthDay: DailyPercentiles]] = [:]
        var years: [String: ClosedRange<Int>] = [:]

        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("#") || line.trimmingCharacters(in: .whitespaces).isEmpty {
                continue
            }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if columns.isEmpty {
                for (index, name) in fields.enumerated() {
                    columns[name] = index
                }
                continue
            }
            if !sawFormatLine {
                sawFormatLine = true
                continue
            }

            func field(_ name: String) -> String? {
                guard let index = columns[name], index < fields.count else { return nil }
                let value = fields[index].trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }

            guard let code = field("parameter_cd"),
                  let month = field("month_nu").flatMap(Int.init),
                  let day = field("day_nu").flatMap(Int.init) else { continue }

            let percentiles = DailyPercentiles(p10: field("p10_va").flatMap(Double.init),
                                               p25: field("p25_va").flatMap(Double.init),
                                               p50: field("p50_va").flatMap(Double.init),
                                               p75: field("p75_va").flatMap(Double.init),
                                               p90: field("p90_va").flatMap(Double.init),
                                               min: field("min_va").flatMap(Double.init),
                                               max: field("max_va").flatMap(Double.init),
                                               count: field("count_nu").flatMap(Int.init) ?? 0)
            let key = MonthDay(month: month, day: day)
            if let existing = byParameter[code]?[key], existing.count >= percentiles.count {
                continue
            }
            byParameter[code, default: [:]][key] = percentiles

            if let begin = field("begin_yr").flatMap(Int.init), let end = field("end_yr").flatMap(Int.init), begin <= end {
                if let current = years[code] {
                    years[code] = min(current.lowerBound, begin)...max(current.upperBound, end)
                } else {
                    years[code] = begin...end
                }
            }
        }

        return DailyStatistics(byParameter: byParameter, yearsOfRecord: years)
    }

    public static let sample: DailyStatistics = {
        var flow: [MonthDay: DailyPercentiles] = [:]
        var temperature: [MonthDay: DailyPercentiles] = [:]
        var height: [MonthDay: DailyPercentiles] = [:]
        for month in 1...12 {
            for day in 1...31 {
                let key = MonthDay(month: month, day: day)
                flow[key] = DailyPercentiles(p10: 600, p25: 900, p50: 1300, p75: 2000, p90: 3100, min: 310, max: 9800, count: 38)
                temperature[key] = DailyPercentiles(p10: 10, p25: 12, p50: 13.5, p75: 15, p90: 17, min: 7, max: 20, count: 31)
                height[key] = DailyPercentiles(p10: 4.1, p25: 4.6, p50: 5.2, p75: 6.0, p90: 6.8, min: 3.4, max: 11.2, count: 38)
            }
        }
        return DailyStatistics(byParameter: ["00060": flow, "00010": temperature, "00065": height],
                               yearsOfRecord: ["00060": 1988...2026, "00010": 1995...2026, "00065": 1988...2026])
    }()
}
