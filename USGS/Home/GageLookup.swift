//
//  GageLookup.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

extension CLLocationCoordinate2D {
    func distance(to other: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }
}

extension BasicLocation {
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: geo.latitude, longitude: geo.longitude)
    }
}

extension UserSavedCoordinate {
    var displayName: String {
        name.isEmpty ? "Unnamed place" : name
    }
}

extension SharedViewModel {
    func savedGage(_ id: String) -> Location? {
        currentProfile?.gauges.first(where: { $0.id == id })
    }

    /// A gage whether or not it's saved.
    func gage(_ id: String) -> Location? {
        savedGage(id) ?? previews[id]
    }

    /// Changes only reach saved gages, since only those keep settings.
    func binding(forGage id: String) -> Binding<Location?> {
        Binding(get: {
            self.gage(id)
        }, set: { new in
            if let new, let index = self.currentProfile?.gauges.firstIndex(where: { $0.id == id }) {
                self.currentProfile?.gauges[index] = new
            }
        })
    }
}

extension Location {
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
    }

    /// Every reading with a recent value, most important first.
    @MainActor var statuses: [GageStatus] {
        StatusCache.statuses(for: self)
    }

    @MainActor var primaryStatus: GageStatus? {
        statuses.first
    }

    /// The reading that leads the River Report Card: the most important one that can be compared with past years.
    @MainActor var reportCardStatus: GageStatus? {
        statuses.first(where: { $0.condition != nil && $0.comparison != nil })
    }

    /// The reading that leads the River Forecast.
    @MainActor var forecastStatus: GageStatus? {
        statuses.first(where: { $0.outlook != nil })
    }

    func openDirections() {
        MKMapItem.openDirections(to: coordinate, name: displayTitle)
    }
}

extension MKMapItem {
    static func openDirections(to coordinate: CLLocationCoordinate2D, name: String) {
        let item: MKMapItem
        if #available(iOS 26, *) {
            item = MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
        } else {
            item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        }
        item.name = name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}

/// Working out a status parses a week of readings, and the map, list and gage sheet all need the same ones.
@MainActor
private enum StatusCache {
    struct Key: Equatable {
        let fetchedAt: Date?
        let metricCount: Int
        let hasStatistics: Bool
        let hasRecords: Bool
        let forecast: StreamForecast?
    }

    static var entries: [String: (key: Key, statuses: [GageStatus])] = [:]

    static func statuses(for location: Location) -> [GageStatus] {
        let key = Key(fetchedAt: location.fetchedAt, metricCount: location.metrics.count,
                      hasStatistics: location.statistics != nil,
                      hasRecords: location.statistics?.hasRecords ?? false, forecast: location.forecast)
        if let entry = entries[location.id], entry.key == key {
            return entry.statuses
        }
        let statuses = location.metrics
            .compactMap { location.status(forCode: $0.descriptor.code, statistics: location.statistics) }
            .filter { $0.latest != nil }
            .sorted(by: { $0.kind.heroPriority < $1.kind.heroPriority })
        entries[location.id] = (key, statuses)
        return statuses
    }
}
