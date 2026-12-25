//
//  AppRouter.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

/// What the main sheet is showing.
enum Route: Hashable {
    case home
    case search
}

/// Something with its own page, in the sheet over the main one.
enum Detail: Hashable {
    case gage(String)
    case parking(ParkingSpot)

    var item: MapItem {
        switch self {
        case .gage(let id): .gage(id)
        case .parking(let spot): .parking(spot.id)
        }
    }
}

enum SheetStop: CaseIterable {
    case peek, middle, large

    static let peekHeight: CGFloat = 132
    static let middleFraction: CGFloat = 0.5

    var detent: PresentationDetent {
        switch self {
        case .peek: .height(Self.peekHeight)
        case .middle: .fraction(Self.middleFraction)
        case .large: .large
        }
    }

    init(_ detent: PresentationDetent) {
        self = Self.allCases.first(where: { $0.detent == detent }) ?? .middle
    }
}

/// Opens over the sheet, for editing.
enum Modal: Hashable, Identifiable {
    case widgetEditor(String)
    case rename(String)

    var id: Self { self }
}

/// The map, as far as the router is concerned.
@MainActor
protocol MapMoving: AnyObject {
    /// Whether a place is on screen and not under the sheet.
    func shows(_ coordinate: CLLocationCoordinate2D) -> Bool
    func stop()
    func go(to region: MKCoordinateRegion, duration: TimeInterval)
    func go(to camera: MapCamera, by way: MapCamera?, duration: TimeInterval)
    func goToUser(duration: TimeInterval)
}

/// The only place that moves the map or the sheet. Views say what the person did, and `choreography` decides what follows:
/// - The map shows what the sheet is talking about.
/// - The sheet takes only the space the task needs.
/// - Touching the map stops any movement, and nothing moves again until the person chooses something.
@MainActor
@Observable
final class AppRouter {
    private(set) var route: Route = .home
    var sheet: SheetStop = .middle
    var modal: Modal?
    /// The gage the person is being asked about before it's removed.
    var removing: String?
    /// Covers the whole screen, so the map and sheet are left exactly as they were.
    var report: Report?

    /// The pages in the sheet over the main one, with the one that's showing last. Only a waypoint opened from a gage has
    /// another page under it. Kept after the sheet closes, so it isn't empty as it slides away.
    private(set) var details: [Detail] = []
    private(set) var isDetailOpen = false
    var detailSheet: SheetStop = .middle {
        didSet { matchCoveredSheet() }
    }

    /// Whether the person has moved the map since the current route opened.
    private(set) var hasPanned = false
    /// Counts selections and saves, for haptics.
    private(set) var selections = 0
    private(set) var saves = 0

    private static let wideDistance: CLLocationDistance = 60_000
    private static let gageDistance: CLLocationDistance = 6_000
    private static let parkingDistance: CLLocationDistance = 2_000
    private static let layerDistance: CLLocationDistance = 12_000

    /// What to go back to when a page closes.
    private struct Stop {
        var sheet: SheetStop
        var camera: MapCamera?
        var hasPanned: Bool
        /// They had set up their own view of the map and picked something from it, so that's where closing leads.
        var returnsToView = false
    }

    private enum Destination {
        case camera(MapCamera)
        case region(MKCoordinateRegion)
    }

    private enum CameraMove {
        case hold
        case fly(CLLocationCoordinate2D, distance: CLLocationDistance)
    }

    @ObservationIgnored private var camera: MapCamera?
    @ObservationIgnored private weak var map: MapMoving?
    @ObservationIgnored private var hasLaunched = false
    @ObservationIgnored private var hasFramedLaunch = false
    @ObservationIgnored private var hasMadeRoom = false
    /// How things were before the detail sheet opened.
    @ObservationIgnored private var beforeDetail: Stop?
    /// How the gage's page was before a waypoint opened on top of it.
    @ObservationIgnored private var beforeWaypoint: Stop?
    @ObservationIgnored private var beforeSearch: SheetStop?
    /// Whether the map should go to the layer once it's downloaded. Not if they've moved on to something else by then.
    @ObservationIgnored private var revealsDownload = false
    @ObservationIgnored private var download: Task<Void, Never>?
    @ObservationIgnored private var wantedLayer = MapLayer.access
    private let vm = SharedViewModel.shared
    private let layers = MapLayerStore.shared

    private var detail: Detail? {
        isDetailOpen ? details.last : nil
    }

    /// What the page on screen is about, which is the pin the map shows as open.
    var openItem: MapItem? {
        detail?.item
    }

    /// The open gage, even while a waypoint covers its page.
    var openGageID: String? {
        guard isDetailOpen else { return nil }
        for case .gage(let id) in details {
            return id
        }
        return nil
    }

    var openParking: ParkingSpot? {
        if case .parking(let spot) = detail { spot } else { nil }
    }

    // MARK: Choreography

    private func flight(to detail: Detail) -> CameraMove {
        switch detail {
        case .gage(let id):
            coordinate(ofGage: id).map { .fly($0, distance: Self.gageDistance) } ?? .hold
        case .parking(let spot):
            .fly(spot.point.coordinate, distance: Self.parkingDistance)
        }
    }

    // MARK: What the person did

    func connect(to map: MapMoving) {
        self.map = map
        frameLaunch()
    }

    func launch() {
        guard !hasLaunched else { return }
        hasLaunched = true
        frameLaunch()
    }

    /// The map and the rest of the app can be ready in either order.
    private func frameLaunch() {
        guard hasLaunched, !hasFramedLaunch, let map else { return }
        hasFramedLaunch = true
        // A widget may have opened a gage before there was a map to show it on.
        if let detail {
            perform(flight(to: detail))
            return
        }
        if let allGages {
            move(to: allGages, duration: 0)
        } else {
            move(to: .region(Self.continentalUS), duration: 0)
            map.goToUser(duration: 0)
        }
    }

    /// Frames every saved gage. Nil when there are none.
    private var allGages: Destination? {
        let saved = (vm.currentProfile?.gauges ?? []).map(\.coordinate)
        return saved.isEmpty ? nil : Self.framing(saved)
    }

    func openGage(_ location: Location, fromMap: Bool = false) {
        if vm.savedGage(location.id) == nil {
            vm.loadGage(location)
        } else {
            vm.loadStatisticsIfNeeded(for: location.id)
        }
        showGage(location.id, fromMap: fromMap)
    }

    /// Opens a saved gage from a widget, from wherever the app was left.
    func openLink(toGage id: String) {
        guard let location = vm.savedGage(id) else { return }
        hasLaunched = true
        // The detail sheet can't slide in until whatever covers the main one is gone.
        let isCovered = !isDetailOpen && (modal != nil || removing != nil)
        modal = nil
        removing = nil
        report = nil
        if route == .search {
            closeSearch()
        }
        guard isCovered else {
            openGage(location)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            openGage(location)
        }
    }

    func openFromMap(_ item: MapItem) {
        switch item {
        case .gage(let id):
            if let location = vm.gage(id) ?? vm.allLocations.first(where: { $0.id == id }).map({ Location($0) }) {
                openGage(location, fromMap: true)
            }
        case .parking(let id):
            openParking(id)
        }
    }

    /// Tapping the pin of what's already open brings them back to it: its page if that's lowered, and its place on the map.
    func returnToOpenItem() {
        raiseDetail()
        if hasPanned {
            recenter()
        }
    }

    /// Over a gage, the waypoint takes its place in the same sheet, and closing it leads back to the gage.
    func openParking(_ id: String) {
        guard openItem != .parking(id), let spot = layers.parkingSpot(id) else { return }
        let new = Detail.parking(spot)
        switch detail {
        case .gage(let gage):
            beforeWaypoint = Stop(sheet: detailSheet, camera: camera, hasPanned: hasPanned)
            show([.gage(gage), new], at: .middle)
        case .parking:
            show(Array(details.dropLast()) + [new])
        case nil:
            beforeDetail = Stop(sheet: sheet, camera: camera, hasPanned: hasPanned)
            show([new], at: .middle)
        }
    }

    /// The ✕ on what's open.
    func closeDetail() {
        switch detail {
        case .gage:
            closeGage()
        case .parking:
            closeParking(holdsOverHome: false)
        case nil:
            break
        }
    }

    /// Done with this river, so back to all of them, even if they looked around while it was open.
    private func closeGage() {
        guard let earlier = endDetail() else { return }
        hasPanned = earlier.returnsToView
        // Search didn't move the map, so going back to it returns to what they were looking at.
        let keepsView = earlier.returnsToView || route == .search
        let view = earlier.camera.map { Destination.camera($0) }
        if let destination = keepsView ? view ?? allGages : allGages ?? view {
            move(to: destination, duration: 1.1)
        }
    }

    /// What the map does depends on what's underneath:
    /// - If they moved the map while the waypoint was open, it's theirs, and it stays.
    /// - Over a gage, it goes back to how it was, so the map matches the page that's showing again.
    /// - Over My Gages or search, no one place is showing. ✕ undoes opening it, while tapping empty map means they like it where it is.
    private func closeParking(holdsOverHome: Bool) {
        guard case .parking = detail else { return }
        let isOverGage = details.count > 1
        guard let earlier = isOverGage ? returnToGage() : endDetail(), !hasPanned else { return }
        if holdsOverHome, !isOverGage {
            hasPanned = true
            map?.stop()
            return
        }
        hasPanned = earlier.hasPanned
        if let camera = earlier.camera {
            move(to: .camera(camera), duration: 0.8)
        }
    }

    /// Tapping empty map closes what's on top. With nothing left open, the map holds still, since they're already looking where
    /// they want to be.
    func letGo() {
        switch detail {
        case .gage:
            guard endDetail() != nil else { return }
            // It may still be on its way there.
            map?.stop()
            hasPanned = true
            // Search was as tall as it goes, which would cover the map they just chose.
            if sheet == .large {
                sheet = .middle
            }
        case .parking:
            closeParking(holdsOverHome: true)
        case nil:
            break
        }
    }

    /// Tapping the lowered detail sheet means they want to read it.
    func raiseDetail() {
        if detailSheet == .peek {
            detailSheet = .middle
        }
    }

    func startSearch() {
        guard route != .search else { return }
        revealsDownload = false
        beforeSearch = sheet
        withAnimation(Self.contentAnimation) {
            route = .search
        }
        sheet = .large
        map?.stop()
    }

    /// Opening search didn't move the map, so closing it doesn't either.
    func closeSearch() {
        guard route == .search else { return }
        withAnimation(Self.contentAnimation) {
            route = .home
        }
        let stop = beforeSearch ?? .middle
        beforeSearch = nil
        if isDetailOpen {
            beforeDetail?.sheet = stop
            matchCoveredSheet()
        } else {
            sheet = stop
        }
        hasMadeRoom = false
    }

    func saveGage(_ location: Location) {
        vm.addFavoriteLocation(location)
        saves += 1
    }

    // MARK: Layers

    func setLayer(_ layer: MapLayer, isOn: Bool) {
        guard isOn else {
            if layer == .parking {
                closeParking(holdsOverHome: true)
            }
            layers.setShown(false, layer)
            return
        }
        if layers.isDownloaded {
            layers.setShown(true, layer)
            reveal(layer)
        } else {
            startDownload(showing: layer)
        }
    }

    func deleteLayers() {
        closeParking(holdsOverHome: true)
        layers.delete()
    }

    func retryDownload() {
        startDownload(showing: wantedLayer)
    }

    func cancelDownload() {
        download?.cancel()
    }

    /// Goes to the nearest part of a layer that was just turned on, unless some of it is already in view.
    private func reveal(_ layer: MapLayer) {
        guard let camera, let nearest = layers.nearest(layer, to: camera.centerCoordinate) else { return }
        let isInView = camera.distance < layer.visibleDistance
            && camera.centerCoordinate.distance(to: nearest) < camera.distance / 4
        guard !isInView else { return }
        hasPanned = true
        perform(.fly(nearest, distance: Self.layerDistance))
    }

    /// Leaves the map and sheet alone until it's done, so they can keep using them.
    private func startDownload(showing layer: MapLayer) {
        guard download == nil else { return }
        wantedLayer = layer
        revealsDownload = true
        download = Task {
            let outcome = await layers.download()
            download = nil
            guard outcome == .finished else { return }
            layers.setShown(true, layer)
            if revealsDownload {
                reveal(layer)
            }
            try? await Task.sleep(for: .seconds(2))
            // Unless they've deleted it and started again.
            if layers.phase == .finished {
                layers.dismissStatus()
            }
        }
    }

    /// Tapping the lowered sheet means they want to read it.
    func raise() {
        if sheet == .peek {
            sheet = .middle
        }
    }

    /// Asks first when there's something to lose.
    func remove(_ id: String) {
        guard let location = vm.savedGage(id) else { return }
        if location.hasCustomSettings {
            removing = id
        } else {
            confirmRemoval(of: id)
        }
    }

    func confirmRemoval(of id: String) {
        guard let location = vm.savedGage(id) else { return }
        withAnimation {
            vm.removeFavoriteLocation(id)
            // Its page stays open, as a gage that isn't saved.
            if openGageID == id {
                vm.loadGage(location)
            }
        }
    }

    func recenter() {
        hasPanned = false
        if let detail {
            perform(flight(to: detail))
        }
    }

    func showUserLocation() {
        revealsDownload = false
        LocationManager.shared.request()
        hasPanned = true
        map?.goToUser(duration: 0.9)
    }

    func mapMovedByUser() {
        if !hasPanned {
            hasPanned = true
        }
        revealsDownload = false
        // Make room to explore, but only once: if they raise the sheet again, they want it there.
        if route == .home, !isDetailOpen, sheet == .middle, !hasMadeRoom {
            hasMadeRoom = true
            sheet = .peek
        }
    }

    func cameraSettled(_ camera: MapCamera) {
        self.camera = camera
    }

    // MARK: Moving

    private static let contentAnimation: Animation = .smooth(duration: 0.35)

    private func showGage(_ id: String, fromMap: Bool) {
        let new = Detail.gage(id)
        guard detail != new else { return }
        switch detail {
        case .gage:
            show([new])
        case .parking where details.first == new:
            // It was waiting under the waypoint.
            _ = returnToGage()
            raiseDetail()
            arrive(at: new)
        case .parking:
            // Flying to a waypoint wasn't their own look around, so what counts is the view from before that.
            if details.count == 1 {
                if hasPanned {
                    beforeDetail?.camera = camera
                    beforeDetail?.hasPanned = true
                }
                beforeDetail?.returnsToView = fromMap && beforeDetail?.hasPanned == true
            }
            show([new], at: .middle)
        case nil:
            beforeDetail = Stop(sheet: sheet, camera: camera, hasPanned: hasPanned, returnsToView: fromMap && hasPanned)
            show([new], at: .middle)
        }
    }

    /// Without a stop, the sheet stays at the height they left it.
    private func show(_ pages: [Detail], at stop: SheetStop? = nil) {
        guard let new = pages.last else { return }
        withAnimation(isDetailOpen ? Self.contentAnimation : nil) {
            details = pages
        }
        withAnimation(Self.contentAnimation) {
            isDetailOpen = true
        }
        if pages.count == 1 {
            beforeWaypoint = nil
        }
        // Even at the same stop, this lowers the main sheet out of the way.
        detailSheet = stop ?? detailSheet
        arrive(at: new)
    }

    private func arrive(at detail: Detail) {
        revealsDownload = false
        hasPanned = false
        selections += 1
        perform(flight(to: detail))
    }

    /// Slides the detail sheet away and puts the main one back as it was, leaving the map to the caller.
    private func endDetail() -> Stop? {
        guard isDetailOpen, let earlier = beforeDetail else { return nil }
        withAnimation(Self.contentAnimation) {
            isDetailOpen = false
        }
        beforeDetail = nil
        beforeWaypoint = nil
        hasMadeRoom = false
        sheet = earlier.sheet
        return earlier
    }

    /// Takes the waypoint off the gage's page, leaving the map to the caller.
    private func returnToGage() -> Stop? {
        guard details.count > 1, let earlier = beforeWaypoint else { return nil }
        withAnimation(Self.contentAnimation) {
            details.removeLast()
        }
        beforeWaypoint = nil
        detailSheet = earlier.sheet
        return earlier
    }

    /// The main sheet waits at half height under the detail sheet, so it's already in place when that slides away. It's lower only
    /// if they left it lowered, or if the detail sheet is, since it would cover the map.
    private func matchCoveredSheet() {
        guard isDetailOpen, let beforeDetail else { return }
        let covered: SheetStop = beforeDetail.sheet == .peek || detailSheet == .peek ? .peek : .middle
        if sheet != covered {
            sheet = covered
        }
    }

    private func perform(_ camera: CameraMove) {
        switch camera {
        case .hold:
            map?.stop()
        case .fly(let target, let distance):
            fly(to: target, distance: distance)
        }
    }

    /// Zooms straight in on something they can already see. Otherwise it goes by way of a wider view when the target is far, so
    /// it's clear where the map went.
    private func fly(to target: CLLocationCoordinate2D, distance: CLLocationDistance) {
        let isInView = map?.shows(target) == true
        // If they've already zoomed in on it, choosing it shouldn't pull them back out.
        let distance = isInView ? min(distance, camera?.distance ?? distance) : distance
        let destination = MapCamera(centerCoordinate: target, distance: distance)
        let isNear = camera.map { $0.distance < Self.wideDistance && $0.centerCoordinate.distance(to: target) < 20_000 } ?? false
        // Already counts as the current view, so a page opened mid-flight comes back here when it closes.
        camera = destination
        if isNear {
            map?.go(to: destination, by: nil, duration: 0.8)
        } else if isInView {
            map?.go(to: destination, by: nil, duration: 1.2)
        } else {
            map?.go(to: destination, by: MapCamera(centerCoordinate: target, distance: Self.wideDistance), duration: 1.1)
        }
    }

    private func move(to destination: Destination, duration: TimeInterval) {
        switch destination {
        case .camera(let camera): map?.go(to: camera, by: nil, duration: duration)
        case .region(let region): map?.go(to: region, duration: duration)
        }
    }

    // MARK: Places on the map

    private static let continentalUS = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35),
                                                          span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 60))

    private static func framing(_ coordinates: [CLLocationCoordinate2D]) -> Destination {
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        guard let south = latitudes.min(), let north = latitudes.max(),
              let west = longitudes.min(), let east = longitudes.max() else { return .region(continentalUS) }
        return .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2),
                                          span: MKCoordinateSpan(latitudeDelta: max(0.3, (north - south) * 1.4),
                                                                 longitudeDelta: max(0.3, (east - west) * 1.4))))
    }

    private func coordinate(ofGage id: String) -> CLLocationCoordinate2D? {
        vm.gage(id)?.coordinate
    }
}
