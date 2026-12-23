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

    @Published public var selectedTab: SharedViewModel.Tab = .conditions
    @Published public var nav: NavigationPath = .init()
    @Published public var allLocations: [BasicLocation] = []

    @Published public var currentProfile: Profile? = nil

    static let data = UserDefaults(suiteName: "group.com.jmelitski.USGS")
    static let isWidget = Bundle.main.bundleIdentifier?.hasSuffix("Widget") ?? false
    static let foregroundRefreshInterval: TimeInterval = 2 * 60
    var profileUpdater: (any Cancellable)? = nil
    var widgetReloader: (any Cancellable)? = nil
    @MainActor private var refreshTask: Task<Void, Never>?
    @MainActor private var lastRefresh: Date?

    init() {
        guard !Self.isWidget else { return }

        let needsLegacyMigration = Self.data?.data(forKey: Self.profileKey) == nil || Self.data?.bool(forKey: Self.legacyMigrationPendingKey) == true
        self.reloadCachedProfile()

        self.profileUpdater = self.$currentProfile.dropFirst().sink { newProfile in
            guard let newProfile, let data = try? JSONEncoder().encode(newProfile) else { return }
            Self.data?.set(data, forKey: Self.profileKey)
        }
        // Gages arrive one at a time during a refresh, so wait for a pause before reloading widgets.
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

    public func resetState(reloadWidgets: Bool = true, completion: (() -> ())? = nil) {
        Task { @MainActor in
            self.reloadCachedProfile()
            await self.refreshData()
            if reloadWidgets {
                WidgetCenter.shared.reloadTimelines(ofKind: "USGS_Widget")
            }
            completion?()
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
        self.currentProfile?.gauges.append(location)
    }

    public func removeFavoriteLocation(_ id: String) {
        self.currentProfile?.gauges.removeAll(where: { $0.id == id })
    }

    public enum Tab {
        case conditions, fish, trips, maps
    }

    /// Refreshes every saved gage. A call made while a refresh is running waits for that one instead of starting another.
    @MainActor public func refreshData(includesStatistics: Bool = true) async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        let task = Task { @MainActor in
            await self.performRefresh(includesStatistics: includesStatistics)
        }
        refreshTask = task
        await task.value
        refreshTask = nil
        lastRefresh = .now
    }

    /// Called when the app returns to the foreground. The first refresh happens at launch.
    @MainActor public func refreshIfStale() async {
        guard let lastRefresh, Date.now.timeIntervalSince(lastRefresh) > Self.foregroundRefreshInterval else { return }
        await refreshData(includesStatistics: false)
    }

    @MainActor private func performRefresh(includesStatistics: Bool) async {
        let ids = (self.currentProfile?.gauges ?? []).map(\.id)
        // Forecasts load alongside the readings and are applied afterwards, so they never hold a reading back.
        let forecasts = Task { await Self.fetchForecasts(for: ids) }

        await withTaskGroup(of: Location?.self) { group in
            for id in ids {
                group.addTask {
                    try? await self.fetchLocationData(id, includesStatistics: includesStatistics)
                }
            }
            for await case let updated? in group {
                self.applyReadings(from: updated)
            }
        }

        self.applyForecasts(await forecasts.value)
    }

    @MainActor private func applyReadings(from updated: Location) {
        guard let index = self.currentProfile?.gauges.firstIndex(where: { $0.id == updated.id }),
              let current = self.currentProfile?.gauges[index] else { return }
        var merged = updated
        merged.settings = current.settings
        merged.statistics = updated.statistics ?? current.statistics
        merged.forecast = current.forecast
        self.currentProfile?.gauges[index] = merged
    }

    @MainActor private func applyForecasts(_ forecasts: [String: StreamForecast?]) {
        guard var gauges = self.currentProfile?.gauges else { return }
        var changed = false
        for index in gauges.indices {
            guard let forecast = forecasts[gauges[index].id], gauges[index].forecast != forecast else { continue }
            gauges[index].forecast = forecast
            changed = true
        }
        if changed {
            self.currentProfile?.gauges = gauges
        }
    }

    /// Gages whose request failed are left out, so their last known forecast is kept.
    private static func fetchForecasts(for ids: [String]) async -> [String: StreamForecast?] {
        await withTaskGroup(of: (String, Result<StreamForecast?, any Error>).self) { group in
            for id in ids {
                group.addTask {
                    do {
                        return (id, .success(try await NetworkManager.shared.getForecast(siteId: id)))
                    } catch {
                        return (id, .failure(error))
                    }
                }
            }
            var results: [String: StreamForecast?] = [:]
            for await (id, result) in group {
                if case .success(let forecast) = result {
                    results.updateValue(forecast, forKey: id)
                }
            }
            return results
        }
    }

    @discardableResult
    @MainActor public func fetchLocationData(_ id: String, includesStatistics: Bool = true) async throws -> Location {
        let wantsStatistics = includesStatistics && !Self.isWidget
        async let statistics: DailyStatistics? = wantsStatistics ? (try? await NetworkManager.shared.getDailyStatistics(siteId: id)) : nil
        let data = try await NetworkManager.shared.getUSGSData(for: id)
        let locations = Location.getArray(from: data)
        guard var location = locations.first(where: { $0.id == id }) else { throw USGSDataError.locationNotFound }
        if let statistics = await statistics {
            location.statistics = statistics
        }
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
