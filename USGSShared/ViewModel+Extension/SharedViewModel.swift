//
//  SharedViewModel.swift
//  USGS
//
//  Created by Jonathan Melitski on 5/27/25.
//

import Foundation
import Combine
import SwiftUI
import WidgetKit
import CoreLocation

public class SharedViewModel: ObservableObject {
    public static var shared = SharedViewModel()

    static let favoritesKey = "USGSApp-Favorites"
    static let widgetPreferenceKey = "USGSApp-WidgetPreference"
    static let cacheKey = "USGSApp-Data"
    static let coordinatesStorageKey = "USGSApp-Coordinates"
    static let authenticationCredentialKey = "USGSApp-AuthenticationCredential"
    static let profileKey = "USGSApp-Profile"
    static let profileBackupKey = "USGSApp-Profile-Backup"
    static let legacyMigrationPendingKey = "USGSApp-LegacyMigrationPending"

    @Published public var allLocations: [BasicLocation] = []

    @Published public var currentProfile: Profile? = nil

    /// Gages being viewed that may not be saved. These always have default settings, since custom ones belong to saved gages.
    @Published public private(set) var previews: [String: Location] = [:]
    @Published public private(set) var loadStates: [String: GageLoadState] = [:]

    public enum GageLoadState: Sendable {
        case loading, failed
    }

    static let data = UserDefaults(suiteName: "group.com.jmelitski.USGS")
    static let isWidget = Bundle.main.bundleIdentifier?.hasSuffix("Widget") ?? false
    var profileUpdater: (any Cancellable)? = nil
    var widgetReloader: (any Cancellable)? = nil
    @MainActor private var refreshTask: Task<Void, Never>?
    @MainActor private var statisticsInFlight: Set<String> = []
    @MainActor private var recordsRequested: Set<String> = []
    /// Statistics that arrived before the rest of their gage, kept back so the page appears all at once.
    @MainActor private var heldStatistics: [String: DailyStatistics] = [:]
    /// Past years are usually the last to arrive, but readings shouldn't wait on them forever.
    private static let statisticsPatience: TimeInterval = 10

    init() {
        guard !Self.isWidget else { return }

        let needsLegacyMigration = Self.data?.data(forKey: Self.profileKey) == nil || Self.data?.bool(forKey: Self.legacyMigrationPendingKey) == true
        self.reloadCachedProfile()

        // Saving encodes every reading, so wait for changes to settle. The app also saves when it leaves the foreground.
        self.profileUpdater = self.$currentProfile.dropFirst()
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.saveProfile()
            }
        // The widget reads what the app just loaded instead of loading it again.
        self.widgetReloader = self.$currentProfile.dropFirst()
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { _ in
                WidgetCenter.shared.reloadTimelines(ofKind: "USGS_Widget")
            }

        Task { @MainActor in
            if needsLegacyMigration {
                await self.migrateLegacyFavorites()
            } else {
                Self.removeLegacyKeys()
            }
            await self.refreshData()
        }
    }

    public func saveProfile() {
        guard !Self.isWidget, let currentProfile, let data = try? JSONEncoder().encode(currentProfile) else { return }
        Self.data?.set(data, forKey: Self.profileKey)
    }

    public func reloadCachedProfile() {
        guard let data = Self.data?.data(forKey: Self.profileKey) else {
            self.currentProfile = .empty
            return
        }

        do {
            self.currentProfile = try JSONDecoder().decode(Profile.self, from: data)
        } catch {
            if !Self.isWidget && Self.data?.data(forKey: Self.profileBackupKey) == nil {
                Self.data?.set(data, forKey: Self.profileBackupKey)
            }
            self.currentProfile = .empty
        }
    }

    @MainActor func migrateLegacyFavorites() async {
        guard let favoritesData = Self.data?.data(forKey: Self.favoritesKey),
              let ids = try? JSONDecoder().decode([String].self, from: favoritesData) else {
            Self.data?.removeObject(forKey: Self.legacyMigrationPendingKey)
            return
        }

        Self.data?.set(true, forKey: Self.legacyMigrationPendingKey)

        let cached = Self.data?.data(forKey: Self.cacheKey).flatMap { try? JSONDecoder().decode([String: Location].self, from: $0) } ?? [:]
        var allResolved = true

        for id in ids where !(self.currentProfile?.gauges.contains(where: { $0.id == id }) ?? false) {
            var location = cached[id]
            if location == nil {
                location = try? await self.fetchLocationData(id)
            }
            if let location {
                self.currentProfile?.gauges.append(location)
            } else {
                allResolved = false
            }
        }

        if allResolved {
            Self.removeLegacyKeys()
        }
    }

    static func removeLegacyKeys() {
        [favoritesKey, cacheKey, widgetPreferenceKey, coordinatesStorageKey, authenticationCredentialKey, legacyMigrationPendingKey].forEach { key in
            Self.data?.removeObject(forKey: key)
        }
    }

    public func addFavoriteLocation(_ location: Location) {
        guard !(self.currentProfile?.gauges.contains(where: { $0.id == location.id }) ?? false) else { return }
        self.currentProfile?.gauges.append(location)
        Task { await GageSnapshot(location)?.save(id: location.id) }
    }

    public func removeFavoriteLocation(_ id: String) {
        self.currentProfile?.gauges.removeAll(where: { $0.id == id })
        GageSnapshot.delete(id: id)
    }

    // MARK: Saved gages

    /// Brings saved gages up to date, first from anything the widget has loaded, then from the network for those still
    /// out of date. A call made while a refresh is running waits for that one instead of starting another.
    @MainActor public func refreshData(force: Bool = false) async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        let task = Task { @MainActor in
            await self.performRefresh(force: force)
        }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    @MainActor private func performRefresh(force: Bool) async {
        for gage in self.currentProfile?.gauges ?? [] {
            if let snapshot = await GageSnapshot.load(id: gage.id, newerThan: gage.fetchedAt) {
                update(gage.id) { $0.apply(snapshot) }
            }
        }

        let gages = self.currentProfile?.gauges ?? []
        for gage in gages {
            loadStatisticsIfNeeded(for: gage.id)
        }

        let outdated = gages.filter { force || $0.needsRefresh }
        guard !outdated.isEmpty else { return }
        let ids = outdated.map(\.id)
        let known = Dictionary(outdated.map { ($0.id, $0.metrics) }, uniquingKeysWith: { first, _ in first })

        let forecasts = Task { await GageLoader.forecasts(for: ids) }
        var loaded: Set<String> = []
        await withTaskGroup(of: [String: [LocationDataMetric]].self) { group in
            for start in stride(from: 0, to: ids.count, by: GageLoader.batchSize) {
                let batch = Array(ids[start..<min(start + GageLoader.batchSize, ids.count)])
                group.addTask { await GageLoader.readings(for: batch, known: known) }
            }
            for await readings in group {
                for (id, metrics) in readings {
                    update(id) { $0.applyReadings(metrics, fetchedAt: .now) }
                    loaded.insert(id)
                }
            }
        }
        for (id, result) in await forecasts.value {
            update(id) { $0.applyForecast(result) }
        }

        for gage in self.currentProfile?.gauges ?? [] where loaded.contains(gage.id) {
            await GageSnapshot(gage)?.save(id: gage.id)
        }
    }

    // MARK: Single gages

    /// Loads a gage that may not be saved. Its name and place show immediately through `previews`. Readings, forecast
    /// and past years load at the same time and are published together, so nothing on the page moves once it's there.
    @MainActor public func loadGage(_ location: Location) {
        let id = location.id
        guard loadStates[id] != .loading else { return }
        var preview = self.currentProfile?.gauges.first(where: { $0.id == id }) ?? previews[id] ?? location
        preview.settings = LocationSettings(defaultSettingsFrom: preview.metrics)
        previews[id] = preview
        guard preview.needsRefresh else {
            loadStatisticsIfNeeded(for: id)
            return
        }

        // Set first, so statistics know to wait for the rest.
        loadStates[id] = .loading
        loadStatisticsIfNeeded(for: id)
        let deadline = Date.now.addingTimeInterval(Self.statisticsPatience)
        Task { @MainActor in
            async let forecasts = GageLoader.forecasts(for: [id])
            let readings = await GageLoader.readings(for: [id], known: [id: preview.metrics])
            if let metrics = readings[id] {
                let forecast = await forecasts[id]
                while statisticsInFlight.contains(id), Date.now < deadline {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                let statistics = heldStatistics.removeValue(forKey: id)
                update(id) {
                    $0.applyReadings(metrics, fetchedAt: .now)
                    if let forecast { $0.applyForecast(forecast) }
                    if let statistics { $0.statistics = statistics }
                }
                loadStates[id] = nil
            } else {
                if let statistics = heldStatistics.removeValue(forKey: id) {
                    update(id) { $0.statistics = statistics }
                }
                loadStates[id] = .failed
            }
            if let saved = self.currentProfile?.gauges.first(where: { $0.id == id }) {
                await GageSnapshot(saved)?.save(id: id)
            }
        }
    }

    /// Past years come from a slow service but almost never change, so they load once. A gage opening for the first time
    /// waits for them, up to a point.
    @MainActor public func loadStatisticsIfNeeded(for id: String) {
        let location = self.currentProfile?.gauges.first(where: { $0.id == id }) ?? previews[id]
        guard let location, !statisticsInFlight.contains(id) else { return }
        if let statistics = location.statistics {
            // Saved before record highs and lows were kept. Tried once per launch, as some gages have none.
            guard !statistics.byParameter.isEmpty, !statistics.hasRecords, !recordsRequested.contains(id) else { return }
            recordsRequested.insert(id)
        }
        statisticsInFlight.insert(id)
        Task { @MainActor in
            if let statistics = try? await NetworkManager.shared.getDailyStatistics(siteId: id) {
                if loadStates[id] == .loading {
                    heldStatistics[id] = statistics
                } else {
                    update(id) { $0.statistics = statistics }
                }
            }
            statisticsInFlight.remove(id)
        }
    }

    @MainActor private func update(_ id: String, _ change: (inout Location) -> Void) {
        if var preview = previews[id] {
            change(&preview)
            previews[id] = preview
        }
        if let index = self.currentProfile?.gauges.firstIndex(where: { $0.id == id }), var gage = self.currentProfile?.gauges[index] {
            change(&gage)
            self.currentProfile?.gauges[index] = gage
        }
    }

    // MARK: Widget

    /// The saved gage with the newest data available, loading it only if neither the app nor the widget has recently.
    public static func locationForWidget(id: String) async -> Location? {
        guard let data = Self.data?.data(forKey: profileKey),
              let profile = try? JSONDecoder().decode(Profile.self, from: data),
              var location = profile.gauges.first(where: { $0.id == id }) else { return nil }

        if let snapshot = await GageSnapshot.load(id: id, newerThan: location.fetchedAt) {
            location.apply(snapshot)
        }
        guard location.needsRefresh else { return location }

        async let forecasts = GageLoader.forecasts(for: [id])
        guard let metrics = await GageLoader.readings(for: [id], known: [id: location.metrics])[id] else { return location }
        location.applyReadings(metrics, fetchedAt: .now)
        if let forecast = await forecasts[id] {
            location.applyForecast(forecast)
        }
        await GageSnapshot(location)?.save(id: id)
        return location
    }

    @MainActor func fetchLocationData(_ id: String) async throws -> Location {
        let data = try await NetworkManager.shared.getUSGSData(for: id)
        guard let location = Location.getArray(from: data).first(where: { $0.id == id }) else { throw USGSDataError.locationNotFound }
        return location
    }

    enum USGSDataError: String, LocalizedError {
        case notInLocations = "ILLEGAL STATE: You cannot request data for a location not in favorites (for now)"
        case locationNotFound = "The specified location was not found in the returned data"

        var errorDescription: String? {
            return self.rawValue
        }
    }

}
