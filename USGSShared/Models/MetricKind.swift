//
//  MetricKind.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import Foundation

public struct MetricKind: Sendable {
    public enum Wording: Sendable {
        case flow, temperature, level
    }

    public enum TrendThresholds: Sendable {
        case relative(steady: Double, fast: Double)
        case absolute(steady: Double, fast: Double)
    }

    public let code: String
    public let displayName: String
    public let shortLabel: String
    public let unit: String
    public let unitAttached: Bool
    public let fractionDigits: Int
    public let symbol: String
    public let heroPriority: Int
    public let wording: Wording
    public let trendThresholds: TrendThresholds
    let conversion: @Sendable (Double) -> Double

    init(code: String,
         displayName: String,
         shortLabel: String,
         unit: String,
         unitAttached: Bool = false,
         fractionDigits: Int,
         symbol: String,
         heroPriority: Int,
         wording: Wording = .level,
         trendThresholds: TrendThresholds = .relative(steady: 0.02, fast: 0.10),
         conversion: @escaping @Sendable (Double) -> Double = { $0 }) {
        self.code = code
        self.displayName = displayName
        self.shortLabel = shortLabel
        self.unit = unit
        self.unitAttached = unitAttached
        self.fractionDigits = fractionDigits
        self.symbol = symbol
        self.heroPriority = heroPriority
        self.wording = wording
        self.trendThresholds = trendThresholds
        self.conversion = conversion
    }

    public func convert(_ raw: Double) -> Double {
        conversion(raw)
    }

    public func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(fractionDigits)).grouping(.automatic))
    }

    public func formatWithUnit(_ value: Double) -> String {
        guard !unit.isEmpty else { return format(value) }
        return unitAttached ? "\(format(value))\(unit)" : "\(format(value)) \(unit)"
    }

    public func formatCompact(_ value: Double) -> String {
        wording == .temperature ? "\(format(value))°" : format(value)
    }

    public static func parseRaw(_ string: String) -> Double? {
        guard let value = Double(string.trimmingCharacters(in: .whitespaces)), value.isFinite, value > -999_000 else { return nil }
        return value
    }

    public static func kind(for descriptor: LocationDataMetricDescriptor) -> MetricKind {
        if let known = registry[descriptor.code] {
            return known
        }

        let decoded = decodeEntities(descriptor.name ?? "")
        let parts = decoded.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let name = parts.first.flatMap { $0.isEmpty ? nil : $0 } ?? "Reading \(descriptor.code)"
        // USGS writes "None" for metrics without a unit.
        let unit = parts.count > 1 && parts.last != "None" ? parts.last! : ""

        return MetricKind(code: descriptor.code,
                          displayName: name,
                          shortLabel: name,
                          unit: unit,
                          fractionDigits: 2,
                          symbol: "gauge.with.dots.needle.33percent",
                          heroPriority: 100)
    }

    static func decodeEntities(_ string: String) -> String {
        var result = string
        while let range = result.range(of: #"&#(\d+);"#, options: .regularExpression) {
            let digits = result[range].dropFirst(2).dropLast()
            let replacement = UInt32(digits).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
            result.replaceSubrange(range, with: replacement)
        }
        return result
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    private static let celsiusToFahrenheit: @Sendable (Double) -> Double = { ($0 * 9 / 5) + 32 }

    static let registry: [String: MetricKind] = {
        let kinds: [MetricKind] = [
            MetricKind(code: "00060", displayName: "Streamflow", shortLabel: "CFS", unit: "ft³/s",
                       fractionDigits: 0, symbol: "water.waves", heroPriority: 0, wording: .flow),
            MetricKind(code: "00065", displayName: "Gage height", shortLabel: "Height", unit: "ft",
                       fractionDigits: 2, symbol: "ruler", heroPriority: 1,
                       trendThresholds: .absolute(steady: 0.02, fast: 0.25)),
            MetricKind(code: "72255", displayName: "Water velocity", shortLabel: "Velocity", unit: "ft/s",
                       fractionDigits: 2, symbol: "speedometer", heroPriority: 2, wording: .flow),
            MetricKind(code: "62614", displayName: "Lake elevation", shortLabel: "Elevation", unit: "ft",
                       fractionDigits: 2, symbol: "mountain.2", heroPriority: 3,
                       trendThresholds: .absolute(steady: 0.02, fast: 0.25)),
            MetricKind(code: "00010", displayName: "Water temperature", shortLabel: "Temp", unit: "°F", unitAttached: true,
                       fractionDigits: 1, symbol: "thermometer.medium", heroPriority: 4, wording: .temperature,
                       trendThresholds: .absolute(steady: 0.5, fast: 2.0), conversion: celsiusToFahrenheit),
            MetricKind(code: "00300", displayName: "Dissolved oxygen", shortLabel: "DO", unit: "mg/L",
                       fractionDigits: 1, symbol: "bubbles.and.sparkles", heroPriority: 5,
                       trendThresholds: .absolute(steady: 0.2, fast: 1.0)),
            MetricKind(code: "63680", displayName: "Turbidity", shortLabel: "Turbidity", unit: "FNU",
                       fractionDigits: 1, symbol: "drop.halffull", heroPriority: 6),
            MetricKind(code: "00020", displayName: "Air temperature", shortLabel: "Air", unit: "°F", unitAttached: true,
                       fractionDigits: 1, symbol: "thermometer.sun", heroPriority: 7, wording: .temperature,
                       trendThresholds: .absolute(steady: 1.0, fast: 5.0), conversion: celsiusToFahrenheit),
            MetricKind(code: "00045", displayName: "Precipitation", shortLabel: "Rain", unit: "in",
                       fractionDigits: 2, symbol: "cloud.rain", heroPriority: 8,
                       trendThresholds: .absolute(steady: 0.01, fast: 0.25)),
            MetricKind(code: "00400", displayName: "pH", shortLabel: "pH", unit: "",
                       fractionDigits: 1, symbol: "testtube.2", heroPriority: 9,
                       trendThresholds: .absolute(steady: 0.05, fast: 0.3)),
            MetricKind(code: "00095", displayName: "Specific conductance", shortLabel: "Cond.", unit: "µS/cm",
                       fractionDigits: 0, symbol: "bolt", heroPriority: 10),
            MetricKind(code: "63160", displayName: "Water level", shortLabel: "Level", unit: "ft",
                       fractionDigits: 2, symbol: "ruler", heroPriority: 11,
                       trendThresholds: .absolute(steady: 0.02, fast: 0.25)),
            MetricKind(code: "62615", displayName: "Lake elevation", shortLabel: "Elevation", unit: "ft",
                       fractionDigits: 2, symbol: "mountain.2", heroPriority: 12,
                       trendThresholds: .absolute(steady: 0.02, fast: 0.25)),
            MetricKind(code: "00062", displayName: "Reservoir elevation", shortLabel: "Elevation", unit: "ft",
                       fractionDigits: 2, symbol: "mountain.2", heroPriority: 13,
                       trendThresholds: .absolute(steady: 0.02, fast: 0.25)),
            MetricKind(code: "99409", displayName: "Suspended sediment", shortLabel: "Sediment", unit: "mg/L",
                       fractionDigits: 0, symbol: "aqi.medium", heroPriority: 14),
            MetricKind(code: "80154", displayName: "Suspended sediment", shortLabel: "Sediment", unit: "mg/L",
                       fractionDigits: 0, symbol: "aqi.medium", heroPriority: 15),
            MetricKind(code: "80297", displayName: "Sediment load", shortLabel: "Sed. load", unit: "tons/day",
                       fractionDigits: 0, symbol: "aqi.medium", heroPriority: 16),
            MetricKind(code: "80155", displayName: "Sediment load", shortLabel: "Sed. load", unit: "tons/day",
                       fractionDigits: 0, symbol: "aqi.medium", heroPriority: 17),
            MetricKind(code: "72464", displayName: "Light attenuation", shortLabel: "Light", unit: "",
                       fractionDigits: 2, symbol: "sun.max", heroPriority: 18),
            MetricKind(code: "00301", displayName: "Oxygen saturation", shortLabel: "DO sat.", unit: "%", unitAttached: true,
                       fractionDigits: 0, symbol: "bubbles.and.sparkles", heroPriority: 19),
            MetricKind(code: "99133", displayName: "Nitrate and nitrite", shortLabel: "Nitrate", unit: "mg/L",
                       fractionDigits: 2, symbol: "leaf", heroPriority: 20),
            MetricKind(code: "00021", displayName: "Air temperature", shortLabel: "Air", unit: "°F", unitAttached: true,
                       fractionDigits: 1, symbol: "thermometer.sun", heroPriority: 21, wording: .temperature,
                       trendThresholds: .absolute(steady: 1.0, fast: 5.0)),
        ]
        return Dictionary(uniqueKeysWithValues: kinds.map { ($0.code, $0) })
    }()
}

public struct MetricPoint: Codable, Identifiable, Hashable, Sendable {
    public var id: Date { date }
    public let date: Date
    public let value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}
