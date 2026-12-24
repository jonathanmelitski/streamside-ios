//
//  GageSnapshot.swift
//  USGS
//

import Foundation

/// The latest loaded data for one gage. The app and the widget both write these to the shared container, so whichever
/// loads first saves the other a request. Settings are left out: only the app writes those, in the profile.
struct GageSnapshot: Codable, Sendable {
    let fetchedAt: Date
    let metrics: [LocationDataMetric]
    let forecast: StreamForecast?

    init?(_ location: Location) {
        guard let fetchedAt = location.fetchedAt else { return nil }
        self.fetchedAt = fetchedAt
        self.metrics = location.metrics
        self.forecast = location.forecast
    }

    private static func url(for id: String) -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: "group.com.jmelitski.USGS")?
            .appending(path: "Gages", directoryHint: .isDirectory)
            .appending(path: "\(id).json")
    }

    func save(id: String) async {
        guard let url = Self.url(for: id), let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.modificationDate: fetchedAt], ofItemAtPath: url.path(percentEncoded: false))
    }

    /// Returns nil unless the stored snapshot is newer than `date`.
    static func load(id: String, newerThan date: Date?) async -> GageSnapshot? {
        guard let url = Self.url(for: id) else { return nil }
        // Saving stamps the file with its fetch time, so unchanged files are skipped without being decoded.
        if let date, let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, modified <= date.addingTimeInterval(1) {
            return nil
        }
        guard let data = try? Data(contentsOf: url), let snapshot = try? JSONDecoder().decode(GageSnapshot.self, from: data) else { return nil }
        if let date, snapshot.fetchedAt <= date { return nil }
        return snapshot
    }

    static func delete(id: String) {
        guard let url = Self.url(for: id) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

extension Location {
    static let refreshInterval: TimeInterval = 5 * 60

    var needsRefresh: Bool {
        guard let fetchedAt else { return true }
        return abs(Date.now.timeIntervalSince(fetchedAt)) > Self.refreshInterval
    }

    /// A gage known only by name and place, shown while its readings load.
    public init(_ basic: BasicLocation) {
        self.init(name: basic.name, id: basic.id,
                  location: LocationGeog(latitude: basic.geo.latitude, longitude: basic.geo.longitude),
                  metrics: [])
    }

    mutating func apply(_ snapshot: GageSnapshot) {
        applyReadings(snapshot.metrics, fetchedAt: snapshot.fetchedAt)
        forecast = snapshot.forecast
    }

    mutating func applyReadings(_ new: [LocationDataMetric], fetchedAt: Date) {
        self.fetchedAt = fetchedAt
        guard !new.isEmpty else { return }
        // Default display settings depend on which readings exist, so a gage added before they arrived gets them now.
        if metrics.isEmpty, settings.displaySettings.series.isEmpty, settings.graphSettings.series.isEmpty {
            let defaults = LocationSettings(defaultSettingsFrom: new)
            settings.displaySettings = defaults.displaySettings
            settings.graphSettings = defaults.graphSettings
        }
        metrics = new
    }
}
