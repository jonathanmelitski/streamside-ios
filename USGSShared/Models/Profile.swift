//
//  Profile.swift
//  USGS
//
//  Created by Jonathan Melitski on 10/6/25.
//

public struct Profile: Codable, Sendable {
    public var gauges: [Location]
    public var markers: [UserSavedCoordinate]

    public static let empty = Profile(gauges: [], markers: [])

    public init(gauges: [Location], markers: [UserSavedCoordinate]) {
        self.gauges = gauges
        self.markers = markers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.gauges = (try container.decodeIfPresent([Location].self, forKey: .gauges)) ?? []
        self.markers = (try container.decodeIfPresent([UserSavedCoordinate].self, forKey: .markers)) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case gauges = "gauges"
        case markers = "markers"
    }
}
