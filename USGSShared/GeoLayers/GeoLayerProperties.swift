//
//  GeoLayerProperties.swift
//  USGS
//
//  Typed properties for each layer + the layer catalog.
//  Field names verified against the live services' layer metadata (?f=json).
//

import Foundation

/// Properties of a layer the app knows how to query and label.
public protocol GeoProperties: Decodable, Sendable {
    /// Fields to request from the server (should match the CodingKeys).
    static var outFields: [String] { get }
    /// Label used for markers.
    var title: String? { get }
}

// MARK: - NYS DEC (dil_water_activities)

/// Layers 0 (Inland Trout Stream Fishing) and 1 (Additional Regulations Apply). LineString.
public struct DECTroutStream: GeoProperties {
    public let water: String?
    /// e.g. "Stocked-Extended"
    public let category: String?
    public let reachDescription: String?
    public let specialRegulationArea: String?
    public let harvestRegulation: String?
    public let catchAndReleaseRegulation: String?
    public let restrictions: String?
    public let stockingSchedule: String?
    public let totalTroutStocked: Int?
    public let stockedSpecies: String?
    public let lengthMiles: Double?
    public let comments: String?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case water = "WATER"
        case category = "MGMTCAT"
        case reachDescription = "DESCRIPTION"
        case specialRegulationArea = "SPEREGAREA"
        case harvestRegulation = "HARVESTREG"
        case catchAndReleaseRegulation = "CRREG"
        case restrictions = "RESTRICTIONS"
        case stockingSchedule = "SCHEDULE"
        case totalTroutStocked = "TOTALTROUT"
        case stockedSpecies = "STOCKEDSPECIES"
        case lengthMiles = "LENGTH_MILES"
        case comments = "COMMENTS"
    }

    public static var outFields: [String] { CodingKeys.allCases.map(\.rawValue) }
    public var title: String? { water }
}

/// Layer 2: public fishing rights easements. Polygon.
public struct DECStreamAccess: GeoProperties {
    public let water: String?
    public let agency: String?
    public let comments: String?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case water = "WATER"
        case agency = "AGENCY"
        case comments = "COMMENTS"
    }

    public static var outFields: [String] { CodingKeys.allCases.map(\.rawValue) }
    public var title: String? { water }
}

/// Layer 3: fishing access parking. Point.
public struct DECParkingArea: GeoProperties {
    public let fin: String?
    public let water: String?
    public let agency: String?
    public let comments: String?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case fin = "FIN"
        case water = "WATER"
        case agency = "AGENCY"
        case comments = "COMMENTS"
    }

    public static var outFields: [String] { CodingKeys.allCases.map(\.rawValue) }
    public var title: String? { water.map { "\($0) Parking" } }
}

/// Layer 4: fishing piers & platforms. Point.
public struct DECFishingPier: GeoProperties {
    public let name: String?
    public let facility: String?
    public let details: String?
    public let accessible: String?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case name = "NAME"
        case facility = "FACILITY"
        case details = "DESCRIP"
        case accessible = "ACCESSIBLE"
    }

    public static var outFields: [String] { CodingKeys.allCases.map(\.rawValue) }
    public var title: String? { name ?? facility }
}

/// Layer 5: boat launches. Point.
public struct DECBoatLaunch: GeoProperties {
    public let waterbody: String?
    public let town: String?
    public let county: String?
    public let accessType: String?
    public let webLink: String?
    public let comments: String?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case waterbody = "WATERBODY"
        case town = "TOWN"
        case county = "COUNTY"
        case accessType = "ACCESS_TYP"
        case webLink = "WEBLINK"
        case comments = "COMMENTS"
    }

    public static var outFields: [String] { CodingKeys.allCases.map(\.rawValue) }
    public var title: String? { waterbody }
}

// MARK: - USGS NHDPlus HR

/// Layer 3: NetworkNHDFlowline. LineString.
public struct NHDFlowline: GeoProperties {
    public let name: String?
    /// Strahler stream order (1 = headwater trickle; the Beaver Kill near Roscoe is ~5).
    public let streamOrder: Int?
    public let featureType: Int?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case name = "gnis_name"
        case streamOrder = "streamorde"
        case featureType = "ftype"
    }

    public static var outFields: [String] { CodingKeys.allCases.map(\.rawValue) }
    public var title: String? { name }
}

/// Layer 9: NHDWaterbody. Polygon.
public struct NHDWaterbody: GeoProperties {
    public let name: String?
    public let featureType: Int?
    public let areaSqKm: Double?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case name = "gnis_name"
        case featureType = "ftype"
        case areaSqKm = "areasqkm"
    }

    public static var outFields: [String] { CodingKeys.allCases.map(\.rawValue) }
    public var title: String? { name }
}

// MARK: - Catalog

/// DEC layers are small enough to download statewide (~6k features total).
/// NHD is national and huge: always pass a bounding box to `download(within:)`.
public enum GeoLayers {
    private static let dec = URL(string: "https://gisservices.dec.ny.gov/arcgis/rest/services/dil/dil_water_activities/MapServer")!
    private static let nhd = URL(string: "https://hydro.nationalmap.gov/arcgis/rest/services/NHDPlus_HR/MapServer")!

    public static let decTroutStreams = GeoLayerSource<DECTroutStream>(
        id: "dec_trout_streams", name: "Trout Streams",
        layerURL: dec.appending(path: "0"), pageSize: 1000, states: ["NY"])

    public static let decAdditionalRegulations = GeoLayerSource<DECTroutStream>(
        id: "dec_additional_regs", name: "Additional Regulations",
        layerURL: dec.appending(path: "1"), pageSize: 1000, states: ["NY"])

    public static let decStreamAccess = GeoLayerSource<DECStreamAccess>(
        id: "dec_stream_access", name: "Stream Access Areas",
        layerURL: dec.appending(path: "2"), pageSize: 1000, states: ["NY"])

    public static let decParking = GeoLayerSource<DECParkingArea>(
        id: "dec_parking", name: "Parking Areas",
        layerURL: dec.appending(path: "3"), pageSize: 1000, states: ["NY"])

    public static let decFishingPiers = GeoLayerSource<DECFishingPier>(
        id: "dec_fishing_piers", name: "Fishing Piers & Platforms",
        layerURL: dec.appending(path: "4"), pageSize: 1000, states: ["NY"])

    public static let decBoatLaunches = GeoLayerSource<DECBoatLaunch>(
        id: "dec_boat_launches", name: "Boat Launches",
        layerURL: dec.appending(path: "5"), pageSize: 1000, states: ["NY"])

    public static let nhdStreams = GeoLayerSource<NHDFlowline>(
        id: "nhd_streams", name: "Streams & Rivers",
        layerURL: nhd.appending(path: "3"), whereClause: "streamorde >= 3", pageSize: 2000)

    public static let nhdWaterbodies = GeoLayerSource<NHDWaterbody>(
        id: "nhd_waterbodies", name: "Lakes & Ponds",
        layerURL: nhd.appending(path: "9"), pageSize: 2000)
}
