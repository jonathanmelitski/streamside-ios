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
    case place(UUID)
    case placingPin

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
    var position: MapCameraPosition = .automatic

    /// Whether the person has moved the map since the current route opened.
    private(set) var hasPanned = false
    /// The map location under the crosshair while placing a pin.
    @ObservationIgnored var crosshair: CLLocationCoordinate2D?
    /// Counts selections and saves, for haptics.
    private(set) var selections = 0
    private(set) var saves = 0

    private static let wideDistance: CLLocationDistance = 60_000
    private static let gageDistance: CLLocationDistance = 6_000
    private static let placeDistance: CLLocationDistance = 2_000

    /// What to go back to when the current route closes.
    private struct Stop {
        let route: Route
        let sheet: SheetStop
        let camera: MapCamera?
        let hasPanned: Bool
        /// They had set up their own view of the map and picked something from it, so that's where closing leads.
        var returnsToView = false
    }

    private enum CameraMove {
        case hold
        case fly(CLLocationCoordinate2D, distance: CLLocationDistance)
    }

    @ObservationIgnored private var history: [Stop] = []
    @ObservationIgnored private var camera: MapCamera?
    @ObservationIgnored private var flight: Task<Void, Never>?
    @ObservationIgnored private var hasLaunched = false
    @ObservationIgnored private var hasMadeRoom = false
    private let vm = SharedViewModel.shared

    // MARK: Choreography

    private func choreography(for route: Route) -> (sheet: SheetStop, camera: CameraMove) {
        switch route {
        case .home:
            return (.middle, .hold)
        case .search:
            return (.large, .hold)
        case .gage(let id):
            return (.middle, coordinate(ofGage: id).map { .fly($0, distance: Self.gageDistance) } ?? .hold)
        case .place(let id):
            let place = vm.currentProfile?.markers.first(where: { $0.id == id })
            return (.middle, place.map { .fly($0.location, distance: Self.placeDistance) } ?? .hold)
        case .placingPin:
            return (.peek, .hold)
        }
    }

    // MARK: What the person did

    func launch() {
        guard !hasLaunched else { return }
        hasLaunched = true
        position = allGages ?? .userLocation(fallback: .region(Self.continentalUS))
    }

    /// Frames every saved gage. Nil when there are none.
    private var allGages: MapCameraPosition? {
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

    func openPlace(_ id: UUID, fromMap: Bool = false) {
        openFromHome(.place(id), fromMap: fromMap)
    }

    func startSearch() {
        openFromHome(.search)
    }

    func startPlacingPin() {
        openFromHome(.placingPin)
    }

    func savePin() {
        guard let crosshair else { return }
        let place = UserSavedCoordinate(location: crosshair, name: "")
        vm.addCoordinate(place)
        saves += 1
        openFromHome(.place(place.id))
    }

    func saveGage(_ location: Location) {
        vm.addFavoriteLocation(location)
        saves += 1
    }

    /// Tapping the lowered sheet means they want to read it.
    func raise() {
        // While placing a pin, the map needs the room.
        if sheet == .peek, route != .placingPin {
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
        flight?.cancel()
        withAnimation(Self.contentAnimation) {
            route = stop.route
        }
        sheet = stop.sheet
        hasMadeRoom = false
        switch closed {
        case .gage, .place:
            // Done with this river, so back to all of them, even if they looked around while it was open.
            hasPanned = stop.returnsToView
            let earlier = stop.camera.map { MapCameraPosition.camera($0) }
            if let destination = stop.returnsToView ? earlier ?? allGages : allGages ?? earlier {
                move(to: destination, duration: 1.1)
            }
        case .home, .search, .placingPin:
            // Opening these didn't move the map, so closing them doesn't either.
            hasPanned = hasPanned || stop.hasPanned
        }
    }

    func recenter() {
        hasPanned = false
        perform(choreography(for: route).camera)
    }

    func showUserLocation() {
        LocationManager.shared.request()
        flight?.cancel()
        hasPanned = true
        move(to: .userLocation(fallback: position), duration: 0.9)
    }

    func mapMovedByUser() {
        flight?.cancel()
        if !hasPanned {
            hasPanned = true
        }
        // Make room to explore, but only once: if they raise the sheet again, they want it there.
        if route == .home, sheet == .middle, !hasMadeRoom {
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
        guard new != route else { return }
        if route == .home {
            push(new, returnsToView: fromMap && hasPanned)
        } else {
            history = Array(history.prefix(1))
            show(new)
        }
        switch new {
        case .gage, .place: selections += 1
        case .home, .search, .placingPin: break
        }
    }

    private func push(_ new: Route, returnsToView: Bool) {
        history.append(Stop(route: route, sheet: sheet, camera: camera, hasPanned: hasPanned, returnsToView: returnsToView))
        show(new)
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
        flight?.cancel()
        switch camera {
        case .hold:
            break
        case .fly(let target, let distance):
            fly(to: target, distance: distance)
        }
    }

    /// Goes by way of a wider view when the target is far, so it's clear where the map went.
    private func fly(to target: CLLocationCoordinate2D, distance: CLLocationDistance) {
        let destination = MapCamera(centerCoordinate: target, distance: distance)
        let close = MapCameraPosition.camera(destination)
        let isNear = camera.map { $0.distance < Self.wideDistance && $0.centerCoordinate.distance(to: target) < 20_000 } ?? false
        // Already counts as the current view, so a page opened mid-flight comes back here when it closes.
        camera = destination
        guard !isNear, !UIAccessibility.isReduceMotionEnabled else {
            move(to: close, duration: 0.8)
            return
        }
        move(to: .camera(MapCamera(centerCoordinate: target, distance: Self.wideDistance)), duration: 0.8)
        flight = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            move(to: close, duration: 1.1)
        }
    }

    private func move(to new: MapCameraPosition, duration: Double) {
        if UIAccessibility.isReduceMotionEnabled {
            position = new
        } else {
            withAnimation(.easeInOut(duration: duration)) {
                position = new
            }
        }
    }

    // MARK: Places on the map

    private static let continentalUS = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35),
                                                          span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 60))

    private static func framing(_ coordinates: [CLLocationCoordinate2D]) -> MapCameraPosition {
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        guard let south = latitudes.min(), let north = latitudes.max(),
              let west = longitudes.min(), let east = longitudes.max() else { return .automatic }
        return .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2),
                                          span: MKCoordinateSpan(latitudeDelta: max(0.3, (north - south) * 1.4),
                                                                 longitudeDelta: max(0.3, (east - west) * 1.4))))
    }

    private func coordinate(ofGage id: String) -> CLLocationCoordinate2D? {
        vm.gage(id)?.coordinate
    }
}
