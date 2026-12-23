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
    var profileUpdater: (any Cancellable)? = nil

    init() {
        guard !Self.isWidget else { return }

        let needsLegacyMigration = Self.data?.data(forKey: Self.profileKey) == nil || Self.data?.bool(forKey: Self.legacyMigrationPendingKey) == true
        self.reloadCachedProfile()

        self.profileUpdater = self.$currentProfile.dropFirst().sink { newProfile in
            guard let newProfile, let data = try? JSONEncoder().encode(newProfile) else { return }
            Self.data?.set(data, forKey: Self.profileKey)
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

    @MainActor public func refreshData() async {
        let locs = (self.currentProfile?.gauges ?? [])
        self.currentProfile?.gauges = await withTaskGroup(of: Location.self, returning: [Location].self) { group in
            locs.forEach { loc in
                group.addTask {
                    return ((try? await self.fetchLocationData(String(loc.id))) ?? loc)
                }
            }

            var results: [Location] = []
            for await result in group {
                results.append(result)
            }
            return results
        }
    }

    @discardableResult
    @MainActor public func fetchLocationData(_ id: String) async throws -> Location {
        async let statistics: DailyStatistics? = Self.isWidget ? nil : (try? await NetworkManager.shared.getDailyStatistics(siteId: id))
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
