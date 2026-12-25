//
//  GeoJSON.swift
//  USGS
//
//  Minimal Decodable GeoJSON (RFC 7946) core. Pure value types.
//

import Foundation
import CoreLocation

// MARK: - Geometry

public struct GeoPolygon: Sendable {
    public let outer: [CLLocationCoordinate2D]
    public let holes: [[CLLocationCoordinate2D]]

    init(rings: [[CLLocationCoordinate2D]]) {
        outer = rings.first ?? []
        holes = Array(rings.dropFirst())
    }
}

public enum GeoGeometry: Decodable, Sendable {
    case point(CLLocationCoordinate2D)
    case multiPoint([CLLocationCoordinate2D])
    case lineString([CLLocationCoordinate2D])
    case multiLineString([[CLLocationCoordinate2D]])
    case polygon(GeoPolygon)
    case multiPolygon([GeoPolygon])

    private enum CodingKeys: String, CodingKey { case type, coordinates }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)

        switch type {
        case "Point":
            self = .point(try Self.coordinate(c.decode([Double].self, forKey: .coordinates)))
        case "MultiPoint":
            self = .multiPoint(try c.decode([[Double]].self, forKey: .coordinates).map(Self.coordinate))
        case "LineString":
            self = .lineString(try c.decode([[Double]].self, forKey: .coordinates).map(Self.coordinate))
        case "MultiLineString":
            self = .multiLineString(try c.decode([[[Double]]].self, forKey: .coordinates).map { try $0.map(Self.coordinate) })
        case "Polygon":
            self = .polygon(try Self.polygon(c.decode([[[Double]]].self, forKey: .coordinates)))
        case "MultiPolygon":
            self = .multiPolygon(try c.decode([[[[Double]]]].self, forKey: .coordinates).map(Self.polygon))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unsupported geometry type \(type)")
        }
    }

    /// GeoJSON positions are `[longitude, latitude, (altitude)]`.
    private static func coordinate(_ position: [Double]) throws -> CLLocationCoordinate2D {
        guard position.count >= 2 else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Position needs at least 2 values"))
        }
        return CLLocationCoordinate2D(latitude: position[1], longitude: position[0])
    }

    private static func polygon(_ rings: [[[Double]]]) throws -> GeoPolygon {
        GeoPolygon(rings: try rings.map { try $0.map(coordinate) })
    }
}

// MARK: - Feature

public struct GeoFeature<Properties: Decodable & Sendable>: Decodable, Identifiable, Sendable {
    public let id: String
    /// `nil` when the feature has null or unsupported geometry.
    public let geometry: GeoGeometry?
    public let properties: Properties

    private enum CodingKeys: String, CodingKey { case id, geometry, properties }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let int = try? c.decode(Int.self, forKey: .id) {
            id = String(int)
        } else if let string = try? c.decode(String.self, forKey: .id) {
            id = string
        } else {
            id = UUID().uuidString
        }
        geometry = try? c.decodeIfPresent(GeoGeometry.self, forKey: .geometry)
        properties = try c.decode(Properties.self, forKey: .properties)
    }
}

// MARK: - Collection

public struct GeoFeatureCollection<Properties: Decodable & Sendable>: Decodable, Sendable {
    public let features: [GeoFeature<Properties>]
    /// ArcGIS extension: `true` when the server's max record count truncated the result.
    public let exceededTransferLimit: Bool

    public static var empty: Self { Self(features: [], exceededTransferLimit: false) }

    private init(features: [GeoFeature<Properties>], exceededTransferLimit: Bool) {
        self.features = features
        self.exceededTransferLimit = exceededTransferLimit
    }

    private enum CodingKeys: String, CodingKey { case features, exceededTransferLimit }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        features = try c.decode([GeoFeature<Properties>].self, forKey: .features)
        exceededTransferLimit = try c.decodeIfPresent(Bool.self, forKey: .exceededTransferLimit) ?? false
    }
}
