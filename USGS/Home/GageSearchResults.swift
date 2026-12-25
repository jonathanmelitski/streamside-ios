//
//  GageSearchResults.swift
//  USGS
//

import SwiftUI
import CoreLocation
import USGSShared

/// Every known gage, prepared so that typing "delaware river" finds "E BR DELAWARE R".
private struct GageIndex: Sendable {
    struct Entry: Identifiable, Sendable {
        let id: String
        let title: String
        let subtitle: String?
        let latitude: Double
        let longitude: Double
        let searchText: String
    }

    var entries: [Entry] = []

    static func build(from gages: [(id: String, name: String, latitude: Double, longitude: Double)]) async -> GageIndex {
        await Task.detached(priority: .userInitiated) {
            GageIndex(entries: gages.map { gage in
                let name = SiteName(raw: gage.name)
                return Entry(id: gage.id, title: name.title, subtitle: name.subtitle,
                             latitude: gage.latitude, longitude: gage.longitude,
                             searchText: "\(name.title) \(name.subtitle ?? "") \(gage.name) \(gage.id)".lowercased())
            })
        }.value
    }

    /// Names that start with the search come first, then the nearest.
    func matches(for query: String, near center: CLLocationCoordinate2D?, limit: Int) async -> [Entry] {
        let query = query.lowercased()
        let words = query.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let entries = self.entries
        // Without a location every distance is zero, and names decide the order.
        let latitude = center?.latitude
        let longitude = center?.longitude
        return await Task.detached(priority: .userInitiated) {
            entries
                .filter { entry in words.allSatisfy { entry.searchText.contains($0) } }
                .map { entry in
                    var distance = 0.0
                    if let latitude, let longitude {
                        distance = hypot(entry.latitude - latitude, entry.longitude - longitude)
                    }
                    return (entry: entry, isPrefix: entry.searchText.hasPrefix(query), distance: distance)
                }
                .sorted {
                    if $0.isPrefix != $1.isPrefix { return $0.isPrefix }
                    if $0.distance != $1.distance { return $0.distance < $1.distance }
                    return $0.entry.title < $1.entry.title
                }
                .prefix(limit)
                .map(\.entry)
        }.value
    }

    func nearest(to center: CLLocationCoordinate2D, limit: Int) async -> [Entry] {
        let entries = self.entries
        let latitude = center.latitude
        let longitude = center.longitude
        return await Task.detached(priority: .userInitiated) {
            let scale = cos(latitude * .pi / 180)
            return entries
                .map { (entry: $0, distance: hypot($0.latitude - latitude, ($0.longitude - longitude) * scale)) }
                .sorted { $0.distance < $1.distance }
                .prefix(limit)
                .map(\.entry)
        }.value
    }
}

struct GageSearchResults: View {
    private struct Request: Equatable {
        let query: String
        let gageCount: Int
        let center: CLLocationCoordinate2D?
    }

    @ObservedObject private var vm = SharedViewModel.shared
    @ObservedObject private var locationManager = LocationManager.shared
    @Environment(AppRouter.self) private var router
    @FocusState private var isFocused: Bool
    @State private var query = ""
    @State private var index = GageIndex()
    @State private var results: [GageIndex.Entry] = []
    @State private var hasSearched = false

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search rivers and gages", text: $query)
                        .focused($isFocused)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") {
                            query = ""
                        }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button("Cancel") {
                    isFocused = false
                    router.closeSearch()
                }
            }
            .padding(.horizontal, GageTheme.horizontalPadding)
            .padding(.top, 20)
            .padding(.bottom, 8)

            List {
                if trimmedQuery.isEmpty {
                    nearby
                } else if results.isEmpty, hasSearched {
                    ContentUnavailableView.search(text: trimmedQuery)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    rows
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .onAppear {
            isFocused = true
        }
        .task(id: vm.allLocations.count) {
            index = await .build(from: vm.allLocations.map { ($0.id, $0.name, $0.geo.latitude, $0.geo.longitude) })
        }
        .task(id: Request(query: trimmedQuery, gageCount: index.entries.count, center: locationManager.location)) {
            await search()
        }
    }

    @ViewBuilder
    private var nearby: some View {
        if vm.allLocations.isEmpty {
            HStack(spacing: 12) {
                ProgressView()
                Text("Loading the list of gages")
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
        } else if locationManager.location != nil {
            Section("Near you") {
                rows
            }
        } else if locationManager.locationStatus == .notDetermined {
            Button("Show gages near me", systemImage: "location") {
                locationManager.request()
            }
            .frame(minHeight: 44)
            .listRowBackground(Color.clear)
        }
    }

    private var rows: some View {
        ForEach(results) { entry in
            Button {
                open(entry)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(.headline)
                        if let subtitle = entry.subtitle {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if vm.savedGage(entry.id) != nil {
                        Image(systemName: "star.fill")
                            .foregroundStyle(.yellow)
                            .accessibilityLabel("Saved")
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
        }
    }

    private func search() async {
        guard !trimmedQuery.isEmpty else {
            hasSearched = false
            if let center = locationManager.location {
                let nearest = await index.nearest(to: center, limit: 15)
                if !Task.isCancelled { results = nearest }
            } else {
                results = []
            }
            return
        }
        // Wait for a pause in typing.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let found = await index.matches(for: trimmedQuery, near: locationManager.location, limit: 60)
        guard !Task.isCancelled else { return }
        results = found
        hasSearched = !index.entries.isEmpty
    }

    private func open(_ entry: GageIndex.Entry) {
        guard let location = vm.savedGage(entry.id) ?? vm.allLocations.first(where: { $0.id == entry.id }).map({ Location($0) }) else { return }
        isFocused = false
        router.openGage(location)
    }
}
