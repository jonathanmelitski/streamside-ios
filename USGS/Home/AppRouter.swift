//
//  AppRouter.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

/// What the sheet is showing.
enum Route: Hashable {
    case home
    case search
    case gage(String)

    var gageID: String? {
        if case .gage(let id) = self { id } else { nil }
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

    /// The parking spot in the sheet over the main one. Kept after that closes, so it isn't empty as it slides away.
    private(set) var parking: ParkingSpot?
    private(set) var isParkingOpen = false
    var parkingSheet: SheetStop = .middle {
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

    /// What to go back to when the current route closes.
    private struct Stop {
        let route: Route
        let sheet: SheetStop
        let camera: MapCamera?
        let hasPanned: Bool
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

    @ObservationIgnored private var history: [Stop] = []
    @ObservationIgnored private var camera: MapCamera?
    @ObservationIgnored private weak var map: MapMoving?
    @ObservationIgnored private var hasLaunched = false
    @ObservationIgnored private var hasFramedLaunch = false
    @ObservationIgnored private var hasMadeRoom = false
    /// How things were before the parking sheet opened.
    @ObservationIgnored private var beforeParking: Stop?
    /// Whether the map should go to the layer once it's downloaded. Not if they've moved on to something else by then.
    @ObservationIgnored private var revealsDownload = false
    @ObservationIgnored private var download: Task<Void, Never>?
    @ObservationIgnored private var wantedLayer = MapLayer.access
    private let vm = SharedViewModel.shared
    private let layers = MapLayerStore.shared

    /// What the pages on screen are about, which is the pin the map shows as open.
    var openItem: MapItem? {
        if isParkingOpen, let parking {
            return .parking(parking.id)
        }
        return switch route {
        case .gage(let id): .gage(id)
        case .home, .search: nil
        }
    }

    // MARK: Choreography

    private func choreography(for route: Route) -> (sheet: SheetStop, camera: CameraMove) {
        switch route {
        case .home:
            return (.middle, .hold)
        case .search:
            return (.large, .hold)
        case .gage(let id):
            return (.middle, coordinate(ofGage: id).map { .fly($0, distance: Self.gageDistance) } ?? .hold)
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
        guard route == .home else {
            perform(choreography(for: route).camera)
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
        openFromHome(.gage(location.id), fromMap: fromMap)
    }

    /// Opens a saved gage from a widget, from wherever the app was left.
    func openLink(toGage id: String) {
        guard let location = vm.savedGage(id) else { return }
        hasLaunched = true
        modal = nil
        removing = nil
        report = nil
        openGage(location)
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
        if isParkingOpen {
            raiseParking()
        } else {
            raise()
        }
        if hasPanned {
            recenter()
        }
    }

    /// Slides a second sheet over the main one, which waits underneath exactly as it was.
    func openParking(_ id: String) {
        guard openItem != .parking(id), let spot = layers.parkingSpot(id) else { return }
        revealsDownload = false
        if !isParkingOpen {
            beforeParking = Stop(route: route, sheet: sheet, camera: camera, hasPanned: hasPanned)
            parkingSheet = .middle
        }
        withAnimation(Self.contentAnimation) {
            parking = spot
            isParkingOpen = true
        }
        hasPanned = false
        selections += 1
        perform(.fly(spot.point.coordinate, distance: Self.parkingDistance))
    }

    func closeParking() {
        leaveParking(holdsOverHome: false)
    }

    /// What the map does depends on what's underneath:
    /// - If they moved the map while parking was open, it's theirs, and it stays.
    /// - Over a gage, it goes back to how it was, so the map matches the page that's showing again.
    /// - Over My Gages, no one place is showing. ✕ undoes opening it, while tapping empty map means they like it where it is.
    private func leaveParking(holdsOverHome: Bool) {
        guard let earlier = endParking(), !hasPanned else { return }
        if holdsOverHome, openItem == nil {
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
        if isParkingOpen {
            leaveParking(holdsOverHome: true)
            return
        }
        switch route {
        case .gage:
            guard let stop = history.popLast() else { return }
            // It may still be on its way there.
            map?.stop()
            withAnimation(Self.contentAnimation) {
                route = stop.route
            }
            sheet = stop.sheet
            hasMadeRoom = false
            hasPanned = true
        case .home, .search:
            break
        }
    }

    func raiseParking() {
        if parkingSheet == .peek {
            parkingSheet = .middle
        }
    }

    func startSearch() {
        openFromHome(.search)
    }

    func saveGage(_ location: Location) {
        vm.addFavoriteLocation(location)
        saves += 1
    }

    // MARK: Layers

    func setLayer(_ layer: MapLayer, isOn: Bool) {
        guard isOn else {
            if layer == .parking {
                leaveParking(holdsOverHome: true)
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
        leaveParking(holdsOverHome: true)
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
            if route == .gage(id) {
                vm.loadGage(location)
            }
        }
    }

    func close() {
        guard let stop = history.popLast() else { return }
        let closed = route
        withAnimation(Self.contentAnimation) {
            route = stop.route
        }
        sheet = stop.sheet
        hasMadeRoom = false
        switch closed {
        case .gage:
            // Done with this river, so back to all of them, even if they looked around while it was open.
            hasPanned = stop.returnsToView
            let earlier = stop.camera.map { Destination.camera($0) }
            if let destination = stop.returnsToView ? earlier ?? allGages : allGages ?? earlier {
                move(to: destination, duration: 1.1)
            }
        case .home, .search:
            // Opening these didn't move the map, so closing them doesn't either.
            hasPanned = hasPanned || stop.hasPanned
        }
    }

    func recenter() {
        hasPanned = false
        if isParkingOpen, let parking {
            perform(.fly(parking.point.coordinate, distance: Self.parkingDistance))
        } else {
            perform(choreography(for: route).camera)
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
        if route == .home, !isParkingOpen, sheet == .middle, !hasMadeRoom {
            hasMadeRoom = true
            sheet = .peek
        }
    }

    func cameraSettled(_ camera: MapCamera) {
        self.camera = camera
    }

    // MARK: Moving

    private static let contentAnimation: Animation = .smooth(duration: 0.35)

    /// Opening something new replaces whatever was open, so closing it always leads back to the home sheet.
    private func openFromHome(_ new: Route, fromMap: Bool = false) {
        revealsDownload = false
        let beforeParking = endParking()
        guard new != route else {
            // It was waiting under the parking sheet.
            if beforeParking != nil {
                hasPanned = false
                selections += 1
                raise()
                perform(choreography(for: new).camera)
            }
            return
        }
        if route == .home {
            // Flying to a parking spot wasn't their own look around, so what counts is the view from before that.
            let view = hasPanned ? nil : beforeParking
            let hadPanned = view?.hasPanned ?? hasPanned
            history.append(Stop(route: route, sheet: sheet, camera: view?.camera ?? camera, hasPanned: hadPanned,
                                returnsToView: fromMap && hadPanned))
        } else {
            history = Array(history.prefix(1))
        }
        show(new)
        switch new {
        case .gage: selections += 1
        case .home, .search: break
        }
    }

    /// Slides the parking sheet away and puts the main one back as it was, leaving the map to the caller.
    private func endParking() -> Stop? {
        guard isParkingOpen, let earlier = beforeParking else { return nil }
        isParkingOpen = false
        beforeParking = nil
        sheet = earlier.sheet
        return earlier
    }

    /// The main sheet stays put under the parking sheet, so it's already in place when that slides away. It only goes down
    /// while parking is lowered, when it would otherwise stick up behind.
    private func matchCoveredSheet() {
        guard isParkingOpen, let beforeParking else { return }
        let covered = parkingSheet == .peek ? .peek : beforeParking.sheet
        if sheet != covered {
            sheet = covered
        }
    }

    private func show(_ new: Route) {
        withAnimation(Self.contentAnimation) {
            route = new
        }
        hasPanned = false
        let next = choreography(for: new)
        sheet = next.sheet
        perform(next.camera)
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
