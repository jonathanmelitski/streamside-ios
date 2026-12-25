//
//  GageLoader.swift
//  USGS
//

import Foundation
import os

/// Loads readings from the USGS Water Data API, falling back to the much slower legacy service if that fails.
enum GageLoader {
    /// Gages per request. Batching keeps the request count low, since USGS limits requests per hour.
    static let batchSize = 3

    private static let log = Logger(subsystem: "com.jmelitski.USGS", category: "forecast")

    /// Metrics keyed by site. A site that has reported nothing in the past week is present with an empty array.
    /// Sites that couldn't be loaded are left out.
    static func readings(for sites: [String], known: [String: [LocationDataMetric]]) async -> [String: [LocationDataMetric]] {
        do {
            let series = try await modernSeries(for: sites)
            return await withTaskGroup(of: (String, [LocationDataMetric]).self) { group in
                for site in sites {
                    group.addTask {
                        (site, await metrics(site: site, series: series[site] ?? [:], known: known[site] ?? []))
                    }
                }
                return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
            }
        } catch {
            return await legacyReadings(for: sites)
        }
    }

    // MARK: Water Data API

    private static func modernSeries(for sites: [String]) async throws -> [String: [String: [LocationDataMetricValue]]] {
        let text = try await csv(collection: "continuous", query: [
            URLQueryItem(name: "monitoring_location_id", value: sites.map { "USGS-\($0)" }.joined(separator: ",")),
            URLQueryItem(name: "time", value: "P7D"),
            URLQueryItem(name: "properties", value: "monitoring_location_id,time_series_id,parameter_code,time,value"),
            URLQueryItem(name: "limit", value: "50000"),
        ])
        return parse(text)
    }

    private static func csv(collection: String, query: [URLQueryItem]) async throws -> String {
        var components = URLComponents(string: "https://api.waterdata.usgs.gov/ogcapi/v0/collections/\(collection)/items")!
        components.queryItems = [URLQueryItem(name: "f", value: "csv"), URLQueryItem(name: "skipGeometry", value: "true")] + query
        let request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let text = String(data: data, encoding: .utf8) else {
            throw URLError(.badServerResponse)
        }
        return text
    }

    /// Returns values keyed by site, then by parameter code.
    static func parse(_ text: String) -> [String: [String: [LocationDataMetricValue]]] {
        struct SeriesKey: Hashable {
            let site: String
            let code: String
            let series: String
        }

        var lines = text.split(whereSeparator: \.isNewline).makeIterator()
        guard let header = lines.next() else { return [:] }
        let columns = header.split(separator: ",", omittingEmptySubsequences: false)
        guard let site = columns.firstIndex(of: "monitoring_location_id"),
              let series = columns.firstIndex(of: "time_series_id"),
              let code = columns.firstIndex(of: "parameter_code"),
              let time = columns.firstIndex(of: "time"),
              let value = columns.firstIndex(of: "value") else { return [:] }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ssxxx"
        // Every parameter shares the same timestamps, so each one only needs parsing once.
        var dates: [Substring: Date] = [:]
        var grouped: [SeriesKey: [LocationDataMetricValue]] = [:]

        while let line = lines.next() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count >= columns.count, !fields[value].isEmpty else { continue }
            let date: Date
            if let cached = dates[fields[time]] {
                date = cached
            } else if let parsed = formatter.date(from: String(fields[time])) {
                dates[fields[time]] = parsed
                date = parsed
            } else {
                continue
            }
            let key = SeriesKey(site: String(fields[site].dropFirst("USGS-".count)), code: String(fields[code]), series: String(fields[series]))
            grouped[key, default: []].append(LocationDataMetricValue(value: String(fields[value]), date: date))
        }

        // A site can have several sensors for one parameter. Use the one that reported most recently.
        var result: [String: [String: [LocationDataMetricValue]]] = [:]
        for (key, values) in grouped {
            let sorted = values.sorted(by: { $0.date < $1.date })
            if let existing = result[key.site]?[key.code], let last = existing.last, let newLast = sorted.last,
               (last.date, existing.count) >= (newLast.date, sorted.count) {
                continue
            }
            result[key.site, default: [:]][key.code] = sorted
        }
        return result
    }

    private static func metrics(site: String, series: [String: [LocationDataMetricValue]], known: [LocationDataMetric]) async -> [LocationDataMetric] {
        var descriptors = Dictionary(known.map { ($0.descriptor.code, $0.descriptor) }, uniquingKeysWith: { first, _ in first })
        let unnamed = series.keys.filter { descriptors[$0] == nil && MetricKind.registry[$0] == nil }
        if !unnamed.isEmpty, let names = try? await parameterNames(site: site) {
            for code in unnamed {
                descriptors[code] = names[code].map { LocationDataMetricDescriptor(name: $0, description: nil, code: code) }
            }
        }
        return series
            .map { code, values in
                LocationDataMetric(descriptor: descriptors[code] ?? LocationDataMetricDescriptor(name: nil, description: nil, code: code), value: values)
            }
            .sorted(by: { ($0.kind.heroPriority, $0.descriptor.code) < ($1.kind.heroPriority, $1.descriptor.code) })
    }

    /// Names for parameters the app has no built-in description of, as "name, unit".
    private static func parameterNames(site: String) async throws -> [String: String] {
        let text = try await csv(collection: "time-series-metadata", query: [
            URLQueryItem(name: "monitoring_location_id", value: "USGS-\(site)"),
            URLQueryItem(name: "properties", value: "parameter_code,unit_of_measure,parameter_name"),
            URLQueryItem(name: "limit", value: "500"),
        ])
        var lines = text.split(whereSeparator: \.isNewline).makeIterator()
        guard let header = lines.next() else { return [:] }
        let columns = header.split(separator: ",", omittingEmptySubsequences: false)
        guard let code = columns.firstIndex(of: "parameter_code"),
              let unit = columns.firstIndex(of: "unit_of_measure"),
              let name = columns.firstIndex(of: "parameter_name") else { return [:] }
        var result: [String: String] = [:]
        while let line = lines.next() {
            let fields = quotedFields(line)
            guard fields.count >= columns.count else { continue }
            let shortName = fields[name].split(separator: ",").first.map(String.init) ?? fields[name]
            result[fields[code]] = "\(shortName), \(fields[unit])"
        }
        return result
    }

    private static func quotedFields(_ line: Substring) -> [String] {
        var fields = [""]
        var isQuoted = false
        for character in line {
            switch character {
            case "\"": isQuoted.toggle()
            case "," where !isQuoted: fields.append("")
            default: fields[fields.count - 1].append(character)
            }
        }
        return fields
    }

    // MARK: Legacy service

    private static func legacyReadings(for sites: [String]) async -> [String: [LocationDataMetric]] {
        await withTaskGroup(of: (String, [LocationDataMetric]?).self) { group in
            for site in sites {
                group.addTask {
                    guard let data = try? await NetworkManager.shared.getUSGSData(for: site) else { return (site, nil) }
                    return (site, Location.getArray(from: data).first(where: { $0.id == site })?.metrics ?? [])
                }
            }
            return await group.reduce(into: [:]) { result, loaded in
                if let metrics = loaded.1 {
                    result[loaded.0] = metrics
                }
            }
        }
    }

    // MARK: Forecasts

    static func forecasts(for sites: [String]) async -> [String: ForecastResult] {
        await withTaskGroup(of: (String, ForecastResult).self) { group in
            for site in sites {
                group.addTask {
                    let result = await forecast(for: site)
                    return (site, result)
                }
            }
            var results: [String: ForecastResult] = [:]
            for await (site, result) in group {
                results[site] = result
            }
            return results
        }
    }

    private static func forecast(for site: String) async -> ForecastResult {
        do {
            guard let forecast = try await NetworkManager.shared.getForecast(siteId: site) else { return .noneIssued }
            return .issued(forecast)
        } catch {
            log.error("\(site, privacy: .public) failed: \(String(reflecting: error), privacy: .public)")
            return .failed
        }
    }
}

/// How a forecast request ended. Kept as three plain cases: an optional forecast inside a `Result` was lost in Release builds.
enum ForecastResult: Sendable {
    case issued(StreamForecast)
    case noneIssued
    case failed
}

extension Location {
    /// A failed request leaves the last known forecast in place.
    mutating func applyForecast(_ result: ForecastResult) {
        switch result {
        case .issued(let new): forecast = new
        case .noneIssued: forecast = nil
        case .failed: break
        }
    }
}
