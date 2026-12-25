//
//  MapLayerStore.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

/// Extra map data the person can download. All of it comes from New York's DEC, so it stops at the state line.
enum MapLayer: String, CaseIterable, Identifiable {
    case access, parking

    var id: Self { self }

    var name: String {
        switch self {
        case .access: "Fishing access"
        case .parking: "Parking"
        }
    }

    var symbol: String {
        switch self {
        case .access: "figure.fishing"
        case .parking: "parkingsign"
        }
    }

    /// Not green, blue or red, which mean river conditions.
    static let color = Color.indigo

    /// Beyond this, the layer would only be clutter.
    var visibleDistance: CLLocationDistance {
        switch self {
        case .access: 50_000
        case .parking: 100_000
        }
    }

    fileprivate var file: URL {
        URL.applicationSupportDirectory.appending(path: "MapLayers/\(rawValue).json")
    }
}

struct MapPoint: Codable, Hashable {
    let latitude: Double
    let longitude: Double

    init(_ coordinate: CLLocationCoordinate2D) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct ParkingSpot: Codable, Hashable, Identifiable {
    let id: String
    let water: String?
    let agency: String?
    let comments: String?
    let point: MapPoint

    var title: String {
        water ?? "Fishing access"
    }

    /// Something they may need before they go.
    var permitNotice: String? {
        comments.flatMap { $0.localizedCaseInsensitiveContains("permit") ? $0 : nil }
    }
}

/// A stretch of river the public may fish from.
struct AccessArea: Codable, Identifiable {
    let id: String
    /// Something the state wants people to know, such as needing a permit.
    let note: String?
    let outer: [MapPoint]
    let holes: [[MapPoint]]
    let south: Double
    let north: Double
    let west: Double
    let east: Double

    init?(id: String, note: String?, polygon: GeoPolygon) {
        let latitudes = polygon.outer.map(\.latitude)
        let longitudes = polygon.outer.map(\.longitude)
        guard let south = latitudes.min(), let north = latitudes.max(),
              let west = longitudes.min(), let east = longitudes.max() else { return nil }
        self.id = id
        self.note = note
        self.outer = polygon.outer.map { MapPoint($0) }
        self.holes = polygon.holes.map { $0.map { MapPoint($0) } }
        self.south = south
        self.north = north
        self.west = west
        self.east = east
    }

    var center: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2)
    }

    var mapPolygon: MKPolygon {
        MKPolygon(coordinates: outer.map(\.coordinate), count: outer.count,
                  interiorPolygons: holes.map { MKPolygon(coordinates: $0.map(\.coordinate), count: $0.count) })
    }
}

/// Downloads the layers together, keeps them on the phone for places without signal, and remembers which are turned on.
@MainActor
@Observable
final class MapLayerStore {
    enum Phase: Equatable {
        case idle
        case downloading(Double)
        case finished
        case failed
    }

    enum Outcome {
        case finished, canceled, failed
    }

    static let shared = MapLayerStore()

    private(set) var phase: Phase = .idle
    private(set) var isDownloaded: Bool
    /// Layers that are turned on. Only downloaded ones can be.
    private(set) var shown: Set<MapLayer> = []
    /// Changes whenever the map should look at the layers again.
    private(set) var revision = 0

    /// Changes only when there's different data, not when a layer is turned on or off.
    @ObservationIgnored private(set) var dataRevision = 0
    @ObservationIgnored private(set) var areas: [AccessArea] = []
    @ObservationIgnored private(set) var parking: [ParkingSpot] = []
    @ObservationIgnored private var progress: [MapLayer: Double] = [:]

    private static let shownKey = "shownMapLayers"

    private init() {
        isDownloaded = MapLayer.allCases.allSatisfy { FileManager.default.fileExists(atPath: $0.file.path) }
        guard isDownloaded else { return }
        shown = Set((UserDefaults.standard.stringArray(forKey: Self.shownKey) ?? []).compactMap(MapLayer.init(rawValue:)))
        Task {
            do {
                let saved = try await Self.readFiles()
                // They may have deleted the download in the meantime.
                guard isDownloaded else { return }
                use(saved.areas, saved.parking)
            } catch {
                delete()
            }
        }
    }

    /// The space the download takes up, in bytes.
    var downloadSize: Int64 {
        MapLayer.allCases.reduce(0) { total, layer in
            total + Int64((try? layer.file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    func setShown(_ isShown: Bool, _ layer: MapLayer) {
        if isShown {
            shown.insert(layer)
        } else {
            shown.remove(layer)
        }
        UserDefaults.standard.set(shown.map(\.rawValue), forKey: Self.shownKey)
        revision += 1
    }

    // MARK: Downloading

    func download() async -> Outcome {
        progress = [:]
        phase = .downloading(0)
        do {
            let new = try await Self.fetch { fraction, layer in
                await self.setProgress(fraction, of: layer)
            }
            use(new.areas, new.parking)
            isDownloaded = true
            phase = .finished
            return .finished
        } catch {
            phase = Task.isCancelled ? .idle : .failed
            return Task.isCancelled ? .canceled : .failed
        }
    }

    func dismissStatus() {
        phase = .idle
    }

    func delete() {
        for layer in MapLayer.allCases {
            try? FileManager.default.removeItem(at: layer.file)
        }
        isDownloaded = false
        areas = []
        parking = []
        shown = []
        UserDefaults.standard.removeObject(forKey: Self.shownKey)
        dataRevision += 1
        revision += 1
    }

    private func setProgress(_ fraction: Double, of layer: MapLayer) {
        guard case .downloading = phase else { return }
        progress[layer] = fraction
        // Access areas are nearly all of the download.
        phase = .downloading((progress[.access] ?? 0) * 0.85 + (progress[.parking] ?? 0) * 0.15)
    }

    private func use(_ areas: [AccessArea], _ parking: [ParkingSpot]) {
        self.areas = areas
        self.parking = parking
        dataRevision += 1
        revision += 1
    }

    /// Both or neither. A layer with holes in it would look like there's no access where there is.
    private nonisolated static func fetch(progress: @escaping @Sendable (Double, MapLayer) async -> Void) async throws
        -> (areas: [AccessArea], parking: [ParkingSpot]) {
        async let accessFeatures = complete(GeoLayers.decStreamAccess) { fraction in
            await progress(fraction, .access)
        }
        async let parkingFeatures = complete(GeoLayers.decParking) { fraction in
            await progress(fraction, .parking)
        }

        let areas = try await accessFeatures.flatMap { accessAreas(in: $0) }
        let parking = try await parkingFeatures.compactMap { feature -> ParkingSpot? in
            guard case .point(let coordinate) = feature.geometry else { return nil }
            return ParkingSpot(id: feature.id, water: feature.properties.water, agency: feature.properties.agency,
                               comments: feature.properties.comments, point: MapPoint(coordinate))
        }
        // Canceled just as the last page arrived.
        try Task.checkCancellation()
        try save(areas, for: .access)
        try save(parking, for: .parking)
        return (areas, parking)
    }

    private nonisolated static func complete<Properties>(_ source: GeoLayerSource<Properties>,
                                                         progress: @escaping @Sendable (Double) async -> Void) async throws
        -> [GeoFeature<Properties>] {
        let result = try await source.download(progress: progress)
        guard result.failedPages.isEmpty, !result.features.isEmpty else {
            throw URLError(.cannotLoadFromNetwork)
        }
        return result.features
    }

    private nonisolated static func accessAreas(in feature: GeoFeature<DECStreamAccess>) -> [AccessArea] {
        let comments = feature.properties.comments?.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = comments?.isEmpty == false ? comments : nil
        return switch feature.geometry {
        case .polygon(let polygon):
            [AccessArea(id: feature.id, note: note, polygon: polygon)].compactMap { $0 }
        case .multiPolygon(let polygons):
            polygons.enumerated().compactMap { AccessArea(id: "\(feature.id)-\($0.offset)", note: note, polygon: $0.element) }
        default:
            []
        }
    }

    // MARK: Files

    private nonisolated static func save(_ items: some Encodable, for layer: MapLayer) throws {
        var folder = layer.file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // It can be downloaded again, so it doesn't belong in backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(items).write(to: layer.file, options: .atomic)
    }

    private nonisolated static func readFiles() async throws -> (areas: [AccessArea], parking: [ParkingSpot]) {
        let decoder = JSONDecoder()
        return (try decoder.decode([AccessArea].self, from: Data(contentsOf: MapLayer.access.file)),
                try decoder.decode([ParkingSpot].self, from: Data(contentsOf: MapLayer.parking.file)))
    }

    // MARK: Looking things up

    func parkingSpot(_ id: String) -> ParkingSpot? {
        parking.first(where: { $0.id == id })
    }

    func nearest(_ layer: MapLayer, to center: CLLocationCoordinate2D) -> CLLocationCoordinate2D? {
        let all = switch layer {
        case .access: areas.map(\.center)
        case .parking: parking.map(\.point.coordinate)
        }
        return Self.nearest(all, to: center, limit: 1, at: { $0 }).first
    }

    private static func nearest<Item>(_ items: [Item], to center: CLLocationCoordinate2D, limit: Int,
                                      at coordinate: (Item) -> CLLocationCoordinate2D) -> [Item] {
        guard items.count > limit else { return items }
        // A degree of longitude is shorter than a degree of latitude this far north.
        let scale = cos(center.latitude * .pi / 180)
        return items
            .map { item in
                let point = coordinate(item)
                return (item: item, distance: hypot(point.latitude - center.latitude, (point.longitude - center.longitude) * scale))
            }
            .sorted(by: { $0.distance < $1.distance })
            .prefix(limit)
            .map(\.item)
    }
}
