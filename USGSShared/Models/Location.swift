//
//  Location.swift
//  USGS
//
//  Created by Jonathan Melitski on 5/31/25.
//

import Foundation
import UIKit

public struct Location: Codable, Hashable, Equatable, Identifiable, Sendable {
    public static func == (lhs: Location, rhs: Location) -> Bool {
        return lhs.hashValue == rhs.hashValue
    }

    public let name: String
    public let id: String
    public let location: LocationGeog
    public internal(set) var metrics: [LocationDataMetric]

    public var siteName: SiteName {
        SiteName(raw: name)
    }

    public var displayTitle: String {
        settings.dashboardSettings.titleOverride ?? siteName.title
    }

    public var displaySubtitle: String {
        settings.dashboardSettings.subtitleOverride ?? siteName.subtitle ?? "USGS \(id)"
    }

    public var settings: LocationSettings
    public var statistics: DailyStatistics?
    public var forecast: StreamForecast?
    /// When the readings were last loaded, by either the app or the widget.
    public var fetchedAt: Date?

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decode(String.self, forKey: .name)
        self.id = try container.decode(String.self, forKey: .id)
        self.location = try container.decode(LocationGeog.self, forKey: .location)
        self.metrics = (try? container.decode([LocationDataMetric].self, forKey: .metrics)) ?? []
        self.settings = (try container.decodeIfPresent(LocationSettings.self, forKey: .settings)) ?? .init(isEmpty: true)
        self.statistics = try? container.decodeIfPresent(DailyStatistics.self, forKey: .statistics)
        self.forecast = try? container.decodeIfPresent(StreamForecast.self, forKey: .forecast)
        self.fetchedAt = try? container.decodeIfPresent(Date.self, forKey: .fetchedAt)
    }

    public static func getArray(from data: USGSData) -> [Location] {
        var res: [Location] = []
        var sorted = data.innerData.sources.sorted(by: { $0.sourceInfo.siteName < $1.sourceInfo.siteName })
        guard let first = sorted.first else { return [] }
        var metricsInLoc: [LocationDataMetric] = [.init(descriptor: .init(name: first.variable.name, description: first.variable.description, code: first.variable.code[0].value), value: first.values[0].value.map({ el in
            LocationDataMetricValue(value: el.value, date: el.date)
        }))]
        var loc: USGSDataSourceValue = first
        while !sorted.isEmpty {
            sorted.removeFirst()
            guard let after = sorted.first else {
                res.append(.init(name: loc.sourceInfo.siteName, id: loc.sourceInfo.siteCode[0].value, location: .init(latitude: loc.sourceInfo.geoLocation.geogLocation.latitude, longitude: loc.sourceInfo.geoLocation.geogLocation.longitude), metrics: metricsInLoc))
                return res
            }
            let metric: LocationDataMetric = .init(descriptor: .init(name: after.variable.name, description: after.variable.description, code: after.variable.code[0].value), value: after.values[0].value.map({ el in
                LocationDataMetricValue(value: el.value, date: el.date)
            }))
            if loc.sourceInfo.siteName == after.sourceInfo.siteName {
                // after belongs to the current location
                metricsInLoc.append(metric)
            } else {
                res.append(.init(name: loc.sourceInfo.siteName, id: loc.sourceInfo.siteCode[0].value, location: .init(latitude: loc.sourceInfo.geoLocation.geogLocation.latitude, longitude: loc.sourceInfo.geoLocation.geogLocation.longitude), metrics: metricsInLoc))
                metricsInLoc = [metric]
                loc = after
            }
        }

        return res
    }

    public init(name: String, id: String, location: LocationGeog, metrics: [LocationDataMetric]) {
        self.name = name
        self.id = id
        self.location = location
        self.metrics = metrics

        if let profile = SharedViewModel.shared.currentProfile, let gauge = profile.gauges.first(where: { $0.id == id }) {
            self.settings = gauge.settings
            self.statistics = gauge.statistics
            self.forecast = gauge.forecast
            self.fetchedAt = gauge.fetchedAt
        } else {
            self.settings = LocationSettings(defaultSettingsFrom: metrics)
        }
    }

    public static var sampleData: Location {
        let asset = NSDataAsset(name: "SampleUSGSData")!
        let data = asset.data
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"
        dateFormatter.timeZone = TimeZone(identifier: "America/New_York")
        let dec = JSONDecoder()

        dec.dateDecodingStrategy = .formatted(dateFormatter)
        let usgsData = try! dec.decode(USGSData.self, from: data)
        return Location.getArray(from: usgsData)[0]
    }

    public func withUpdatedSettings(_ modification: (inout LocationSettings) -> Void) -> Location {
        var new = self
        modification(&new.settings)
        return new
    }
}

public enum USGSDataSeries: Codable, CaseIterable {
    case cfs
    case temp

    public var descriptor: LocationDataMetricDescriptor {
        switch self {
        case .cfs:
            return .init(name: nil, description: nil, code: "00060")
        case .temp:
            return .init(name: nil, description: nil, code: "00010")
        }
    }

    public var conversion: ((LocationDataMetricValue) -> LocationDataMetricValue)? {
        switch self {
        case .temp:
            return Self.CtoFconversion
        default:
            return nil
        }
    }

    public var stringSuffix: String {
        switch self {
        case .temp:
            return "°"
        default:
            return ""
        }
    }

    public var labelShort: String {
        switch self {
        case .temp:
            return "TEMP"
        case .cfs:
            return "CFS"
        }
    }


    public static func CtoFconversion(data: LocationDataMetricValue) -> LocationDataMetricValue {
        guard let numTemp = MetricKind.parseRaw(data.value) else { return data }

        let fahrConv = (numTemp * 9/5) + 32
        let fahrString = String(format: "%.1f", fahrConv)

        return .init(value: fahrString, date: data.date)
    }


}

public struct LocationDataMetric: Codable, Hashable, Equatable, Sendable {
    public let descriptor: LocationDataMetricDescriptor
    public let value: [LocationDataMetricValue]

    public var kind: MetricKind {
        MetricKind.kind(for: descriptor)
    }

    public var points: [MetricPoint] {
        let kind = self.kind
        return value
            .compactMap { el in MetricKind.parseRaw(el.value).map { MetricPoint(date: el.date, value: kind.convert($0)) } }
            .sorted(by: { $0.date < $1.date })
    }

    public var latestPoint: MetricPoint? {
        points.last
    }

    public var descriptorSpecificValues: [LocationDataMetricValue] {
        points.map { LocationDataMetricValue(value: String($0.value), date: $0.date) }
    }

    public var descriptorSpecificCurrentValue: Double? {
        latestPoint?.value
    }

    public var descriptorSpecificCurrentValueString: String? {
        guard let value = descriptorSpecificCurrentValue else { return nil }
        return kind.formatCompact(value)
    }

    public var descriptorSpecificLabelShort: String {
        kind.shortLabel
    }

}

public struct LocationDataMetricDescriptor: Codable, Equatable, Hashable, Sendable {
    public static func == (lhs: LocationDataMetricDescriptor, rhs: LocationDataMetricDescriptor) -> Bool {
        return lhs.code == rhs.code
    }

    public let name: String?
    public let description: String?
    public let code: String

    public var parsedLabel: String? {
        MetricKind.kind(for: self).displayName
    }
}

public struct LocationDataMetricValue: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public let value: String
    public let date: Date
}

public struct LocationGeog: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double
}
