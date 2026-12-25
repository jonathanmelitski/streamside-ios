//
//  StableGrid.swift
//  USGS
//

import MapKit

/// Thins out crowded places without pins ever trading places.
///
/// The map is divided into squares that don't move, and each shows only its highest-ranked item. Panning can't change which
/// one that is. Squares divide evenly as the map zooms in, and the winner of a big square also wins its small one, so zooming
/// in only ever adds pins.
struct StableGrid<Item> {
    private struct Entry {
        let point: MKMapPoint
        let rank: UInt64
        let item: Item
    }

    private struct Square: Hashable {
        let x: Int
        let y: Int
    }

    private let entries: [Entry]

    init() {
        entries = []
    }

    init(_ items: [Item], id: (Item) -> String, coordinate: (Item) -> CLLocationCoordinate2D) {
        entries = items
            .map { Entry(point: MKMapPoint(coordinate($0)), rank: Self.rank(id($0)), item: $0) }
            .sorted { $0.rank < $1.rank }
    }

    /// `squareSize` has to be a power of two for squares to divide evenly.
    func items(in rect: MKMapRect, squareSize: Double) -> [Item] {
        // Whole squares only. With part of one, its winner could be out of sight, and another would stand in for it.
        let minX = (rect.minX / squareSize).rounded(.down) * squareSize
        let minY = (rect.minY / squareSize).rounded(.down) * squareSize
        let maxX = (rect.maxX / squareSize).rounded(.up) * squareSize
        let maxY = (rect.maxY / squareSize).rounded(.up) * squareSize

        var taken = Set<Square>()
        var result: [Item] = []
        for entry in entries where entry.point.x >= minX && entry.point.x < maxX && entry.point.y >= minY && entry.point.y < maxY {
            let square = Square(x: Int(entry.point.x / squareSize), y: Int(entry.point.y / squareSize))
            if taken.insert(square).inserted {
                result.append(entry.item)
            }
        }
        return result
    }

    /// Scattered, but the same on every launch. Swift's own hashing changes each time.
    private static func rank(_ id: String) -> UInt64 {
        id.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }
}
