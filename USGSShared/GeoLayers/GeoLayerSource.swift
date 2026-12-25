//
//  GeoLayerSource.swift
//  USGS
//
//  An ArcGIS MapServer layer downloaded in full as GeoJSON: one count query, then every page
//  requested at once in a TaskGroup.
//

import Foundation

public struct GeoBoundingBox: Hashable, Sendable {
    public let west: Double
    public let south: Double
    public let east: Double
    public let north: Double

    public init(west: Double, south: Double, east: Double, north: Double) {
        self.west = west
        self.south = south
        self.east = east
        self.north = north
    }
}

public struct GeoLayerSource<Properties: GeoProperties>: Identifiable, Sendable {
    public let id: String
    public let name: String
    /// ArcGIS layer URL, e.g. `.../MapServer/0`
    public let layerURL: URL
    public let whereClause: String
    /// Features per request; the server's `maxRecordCount` (DEC 1000, NHD 2000).
    public let pageSize: Int
    /// Geometry simplification tolerance in degrees (0.00005 ≈ 5 m).
    public let simplification: Double
    /// State codes this layer covers. Empty means nationwide.
    public let states: [String]

    public init(id: String, name: String, layerURL: URL, whereClause: String = "1=1",
                pageSize: Int, simplification: Double = 0.00005, states: [String] = []) {
        self.id = id
        self.name = name
        self.layerURL = layerURL
        self.whereClause = whereClause
        self.pageSize = pageSize
        self.simplification = simplification
        self.states = states
    }

    // MARK: - Download

    /// Downloads every feature matching `whereClause`, optionally limited to `box`.
    /// Pages that fail (after retries) are reported in the result rather than failing the whole download.
    /// Throws only if the initial count query fails or the task is cancelled.
    /// `progress` receives 0...1 after the count query and after each page completes.
    public func download(within box: GeoBoundingBox? = nil,
                         session: URLSession = .shared,
                         progress: (@Sendable (Double) async -> Void)? = nil) async throws -> GeoLayerDownload<Properties> {
        let total = try await fetch(queryURL(within: box, countOnly: true), as: ArcGISCount.self, session: session).count
        let offsets = Array(stride(from: 0, to: total, by: pageSize))
        let steps = Double(offsets.count + 1)  // count query + pages
        await progress?(1 / steps)

        let result = await withTaskGroup(of: PageResult.self) { group in
            for offset in offsets {
                group.addTask {
                    do {
                        let url = queryURL(within: box, offset: offset)
                        return .success(try await fetch(url, as: GeoFeatureCollection<Properties>.self, session: session))
                    } catch {
                        return .failure(offset: offset, message: error.localizedDescription)
                    }
                }
            }

            var seen = Set<String>()
            var features: [GeoFeature<Properties>] = []
            var failures: [GeoLayerDownload<Properties>.PageFailure] = []

            var completed = 0
            for await result in group {
                switch result {
                case .success(let page):
                    for feature in page.features where seen.insert(feature.id).inserted {
                        features.append(feature)
                    }
                case .failure(let offset, let message):
                    failures.append(.init(offset: offset, message: message))
                }
                completed += 1
                await progress?(Double(completed + 1) / steps)
            }
            return GeoLayerDownload(features: features, totalCount: total, failedPages: failures)
        }

        // Cancelled pages come back as failures; surface cancellation instead of a partial result.
        try Task.checkCancellation()
        return result
    }

    private enum PageResult: Sendable {
        case success(GeoFeatureCollection<Properties>)
        case failure(offset: Int, message: String)
    }

    // MARK: - Query

    func queryURL(within box: GeoBoundingBox?, offset: Int = 0, countOnly: Bool = false) -> URL {
        var items: [(String, String)] = [("where", whereClause)]

        if let box {
            items += [
                ("geometry", "\(box.west),\(box.south),\(box.east),\(box.north)"),
                ("geometryType", "esriGeometryEnvelope"),
                ("spatialRel", "esriSpatialRelIntersects"),
                ("inSR", "4326"),
            ]
        }

        if countOnly {
            items += [("returnCountOnly", "true"), ("f", "json")]
        } else {
            // OBJECTID must be requested for GeoJSON features to carry an `id`,
            // and ordering by it keeps pages stable.
            let fields = (["OBJECTID"] + Properties.outFields).joined(separator: ",")
            items += [
                ("outFields", fields),
                ("outSR", "4326"),
                ("maxAllowableOffset", String(simplification)),
                ("geometryPrecision", "5"),
                ("orderByFields", "OBJECTID"),
                ("resultOffset", String(offset)),
                ("resultRecordCount", String(pageSize)),
                ("f", "geojson"),
            ]
        }

        // Encode strictly so `where` clauses like `streamorde >= 3` survive.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~,"))
        var components = URLComponents(url: layerURL.appending(path: "query"), resolvingAgainstBaseURL: false)!
        components.percentEncodedQueryItems = items.map {
            URLQueryItem(name: $0.0, value: $0.1.addingPercentEncoding(withAllowedCharacters: allowed))
        }
        return components.url!
    }

    /// GET + decode, retrying with backoff: the DEC server randomly answers ~50% of
    /// identical requests with a 404 HTML page.
    private func fetch<T: Decodable>(_ url: URL, as type: T.Type, session: URLSession) async throws -> T {
        var lastError: Error = GeoLayerError.badResponse(status: nil)

        for attempt in 0..<6 {
            if attempt > 0 {
                try await Task.sleep(for: .milliseconds(150 * attempt))
            }
            do {
                let (data, response) = try await session.data(from: url)
                let status = (response as? HTTPURLResponse)?.statusCode
                guard status == 200, !data.isEmpty else {
                    lastError = GeoLayerError.badResponse(status: status)
                    continue
                }
                // ArcGIS reports query errors as 200 + {"error": {...}}
                if let arcError = try? JSONDecoder().decode(ArcGISErrorResponse.self, from: data) {
                    throw GeoLayerError.server(arcError.error.message ?? "code \(arcError.error.code ?? 0)")
                }
                return try JSONDecoder().decode(T.self, from: data)
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch let error as URLError {
                lastError = error
            }
        }
        throw lastError
    }
}

public struct GeoLayerDownload<Properties: GeoProperties>: Sendable {
    public struct PageFailure: Sendable {
        public let offset: Int
        public let message: String
    }

    /// Deduplicated by feature id.
    public let features: [GeoFeature<Properties>]
    /// What the server said matched; compare with `features.count` to spot gaps.
    public let totalCount: Int
    public let failedPages: [PageFailure]
}

public enum GeoLayerError: LocalizedError {
    /// Non-200 or empty body (after retries).
    case badResponse(status: Int?)
    /// The server rejected the query itself — not retried.
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .badResponse(let status): "Server returned \(status.map { "HTTP \($0)" } ?? "an empty response")"
        case .server(let message): "Query error: \(message)"
        }
    }
}

private struct ArcGISCount: Decodable {
    let count: Int
}

private struct ArcGISErrorResponse: Decodable {
    struct Body: Decodable {
        let code: Int?
        let message: String?
    }
    let error: Body
}
