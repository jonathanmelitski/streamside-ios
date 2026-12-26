//
//  Networking.swift
//  USGS
//
//  Created by Jonathan Melitski on 5/26/25.
//
import Foundation
import UIKit

public class NetworkManager {
    public static let shared = NetworkManager()

    public var baseUrl = "https://waterservices.usgs.gov/nwis/iv/"

    public func getUSGSData(for locationId: String) async throws -> USGSData {
        let url: URL = URL(string: "\(baseUrl)?sites=\(locationId)&format=json&period=P7D")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        let (data, _) = try await URLSession.shared.data(for: request)
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"
        dateFormatter.timeZone = TimeZone(identifier: "America/New_York")
        let dec = JSONDecoder()

        dec.dateDecodingStrategy = .formatted(dateFormatter)
        return try dec.decode(USGSData.self, from: data)
    }

    /// The official NWS forecast for a USGS site. Returns nil when none is issued and throws when the request itself fails.
    public func getForecast(siteId: String) async throws -> StreamForecast? {
        let url = URL(string: "https://api.water.noaa.gov/nwps/v1/gauges/\(siteId)/stageflow/forecast")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(NWPSStageFlow.self, from: data).forecast
        case 404:
            return nil
        default:
            throw URLError(.badServerResponse)
        }
    }

    /// Past years for every metric that has them.
    public func getDailyStatistics(siteId: String) async throws -> DailyStatistics {
        do {
            return try await getModernDailyStatistics(siteId: siteId)
        } catch {
            return try await getLegacyDailyStatistics(siteId: siteId)
        }
    }

    /// Each metric is its own request, since USGS takes many times longer to answer for all of them at once.
    private func getModernDailyStatistics(siteId: String) async throws -> DailyStatistics {
        try await withThrowingTaskGroup(of: DailyStatistics.self) { group in
            for code in ["00060", "00065", "00010", "00300", "00400", "63680", "00095"] {
                group.addTask { try await self.getModernDailyStatistics(siteId: siteId, code: code) }
            }
            return try await group.reduce(into: .empty) { $0 = $0.merging($1) }
        }
    }

    private func getModernDailyStatistics(siteId: String, code: String) async throws -> DailyStatistics {
        var components = URLComponents(string: "https://api.waterdata.usgs.gov/statistics/v0/observationNormals")!
        components.queryItems = [
            URLQueryItem(name: "monitoring_location_id", value: "USGS-\(siteId)"),
            URLQueryItem(name: "parameter_code", value: code),
            URLQueryItem(name: "normal_type", value: "DOY"),
            URLQueryItem(name: "computation_type", value: "percentile"),
            URLQueryItem(name: "computation_type", value: "minimum"),
            URLQueryItem(name: "computation_type", value: "maximum"),
        ]
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: components.url!, timeoutInterval: 10))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return DailyStatistics(try JSONDecoder().decode(USGSNormals.self, from: data))
    }

    /// Slow, but it still answers when the newer service is down or has had too many requests from this connection.
    private func getLegacyDailyStatistics(siteId: String) async throws -> DailyStatistics {
        var components = URLComponents(string: "https://waterservices.usgs.gov/nwis/stat/")!
        components.queryItems = [
            URLQueryItem(name: "format", value: "rdb"),
            URLQueryItem(name: "sites", value: siteId),
            URLQueryItem(name: "statReportType", value: "daily"),
            URLQueryItem(name: "statTypeCd", value: "all"),
        ]
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let text = String(data: data, encoding: .utf8) else {
            throw URLError(.badServerResponse)
        }
        return DailyStatistics.parseRDB(text)
    }

    public func getUSGSLocations(in region: USGSBoundingBox) async throws -> USGSData {
        let locationString = "\(String(format: "%.6f", region.westernLong)),\(String(format: "%.6f", region.southernLat)),\(String(format: "%.6f", region.easternLong)),\(String(format: "%.6f", region.northernLat))"
        let url: URL = URL(string: "\(baseUrl)?bBox=\(locationString)&format=json&siteStatus=all&siteType=ST")!

        let (data, _) = try await URLSession.shared.data(from: url)
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"
        dateFormatter.timeZone = TimeZone(identifier: "America/New_York")
        let dec = JSONDecoder()

        dec.dateDecodingStrategy = .formatted(dateFormatter)

        return try dec.decode(USGSData.self, from: data)
    }
}
