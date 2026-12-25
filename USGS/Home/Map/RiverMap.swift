//
//  RiverMap.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

/// Everything the map needs from the rest of the app.
struct MapContents {
    /// Saved gages and the open gage.
    var pins: [PinSpec] = []
    /// The controller reads this from the router. It's here so the map updates when it changes.
    var openItem: MapItem?
    var openParking: ParkingSpot?
    var style = "standard"
    var bottomInset: CGFloat = 0
    var leadingInset: CGFloat = 0
    /// These change when there's something new to look up.
    var gageCount = 0
    var layersRevision = 0
}

struct RiverMap: UIViewRepresentable {
    let controller: RiverMapController
    let contents: MapContents

    @Environment(AppRouter.self) private var router

    func makeUIView(context: Context) -> MKMapView {
        controller.connect(to: router)
        return controller.view
    }

    func updateUIView(_ view: MKMapView, context: Context) {
        controller.update(contents)
    }
}

/// The only compass, so it can sit with the other controls. It shows itself while the map is turned.
struct RiverMapCompass: UIViewRepresentable {
    let controller: RiverMapController

    func makeUIView(context: Context) -> MKCompassButton {
        let button = MKCompassButton(mapView: controller.view)
        button.compassVisibility = .adaptive
        return button
    }

    func updateUIView(_ button: MKCompassButton, context: Context) {}
}

/// Tells the controller when there's somewhere to put things.
private final class MeasuredMapView: MKMapView {
    var onLayout: () -> Void = {}

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout()
    }
}

/// Runs the map. `AppRouter` decides where it goes. This decides how that feels under someone's finger:
/// - Their hand always wins. A drag or pinch ends any flight at once.
/// - Only a real tap opens or closes anything. MapKit changing its own mind never does.
/// - Nothing already on the map is removed and put back. Pins change in place, fade in once and fade out.
@MainActor
final class RiverMapController: NSObject {
    /// Made only once it's needed, since SwiftUI may create this object more than once.
    private(set) lazy var view: MKMapView = makeView()

    private weak var router: AppRouter?
    private let layers = MapLayerStore.shared
    private let pictures = PinPictures()
    private let touches = TouchWatcher()
    private var contents = MapContents()
    private var hasStyle = false

    // Moving
    private var flight: Task<Void, Never>?
    private var isFlying = false
    /// Held until the map has a size, because a view can't be framed without one.
    private var waiting: (() -> Void)?
    /// They asked for their location before it was known.
    private var wantsUserLocation = false

    // Pins
    private var pins: [PinSpec.ID: Pin] = [:]
    private var leaving: [PinSpec.ID: Pin] = [:]
    private var gages = StableGrid<BasicLocation>()
    private var parking = StableGrid<ParkingSpot>()
    private var nearbyGages: [BasicLocation] = []
    private var nearbyParking: [ParkingSpot] = []
    /// The part of the map whose pins are ready. Wider than the screen, so they're there before an edge comes into view.
    private var readyRect = MKMapRect.null
    private var squareExponent = 0
    private var showsGages = false
    private var showsParking = false
    private var lastLook = Date.distantPast
    /// What was open when their finger came down, which is what a tap is about.
    private var openAtTouch: MapItem?
    /// The app is changing the map's selection, so it isn't a tap.
    private var isMatching = false

    // Access areas
    /// Small groups of neighbors, so MapKit only has to draw the few that are close by.
    private var areaGroups: [MKMultiPolygon] = []
    private var areasOnMap: Set<MKMultiPolygon> = []
    private var notes: [(area: MKPolygon, text: String)] = []
    /// The note that's showing.
    private var note: AreaNote?
    private var showsAreas = false
    private var areaRevision = -1

    /// Beyond this, dots would cover the map without telling the person anything.
    private static let gageDistance: CLLocationDistance = 1_000_000
    private static let userDistance: CLLocationDistance = 40_000
    /// Pins are at least about this far apart, so each can be tapped.
    private static let spacing: CGFloat = 48
    /// Many access areas are thinner than a finger.
    private static let areaReach: CGFloat = 16

    private func makeView() -> MKMapView {
        let map = MeasuredMapView(frame: .zero)
        map.delegate = self
        map.showsCompass = false
        map.showsUserLocation = true
        // Its margins follow the sheet, which already allows for the safe area.
        map.insetsLayoutMarginsFromSafeArea = false
        map.onLayout = { [weak self] in self?.layoutChanged() }
        map.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: "gage")
        map.register(PicturePinView.self, forAnnotationViewWithReuseIdentifier: "picture")
        map.register(AreaNoteView.self, forAnnotationViewWithReuseIdentifier: "note")
        map.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: MeasuredMapView, _: UITraitCollection) in
            self?.redrawPictures()
        }

        touches.cancelsTouchesInView = false
        touches.delaysTouchesEnded = false
        touches.delegate = self
        touches.onTouch = { [weak self] in self?.openAtTouch = self?.router?.openItem }
        touches.onDrag = { [weak self] in self?.personMovedMap() }
        map.addGestureRecognizer(touches)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        // Zooming in with a double tap shouldn't also close what they're reading.
        for doubleTap in Self.doubleTaps(in: map) {
            tap.require(toFail: doubleTap)
        }
        map.addGestureRecognizer(tap)
        return map
    }

    private static func doubleTaps(in view: UIView) -> [UITapGestureRecognizer] {
        let own = (view.gestureRecognizers ?? []).compactMap { $0 as? UITapGestureRecognizer }.filter { $0.numberOfTapsRequired == 2 }
        return own + view.subviews.flatMap { doubleTaps(in: $0) }
    }

    // MARK: From SwiftUI

    func connect(to router: AppRouter) {
        self.router = router
        router.connect(to: self)
    }

    func update(_ new: MapContents) {
        let old = contents
        contents = new
        if old.style != new.style || !hasStyle {
            hasStyle = true
            view.preferredConfiguration = Self.configuration(for: new.style)
        }
        if old.bottomInset != new.bottomInset || old.leadingInset != new.leadingInset {
            updateMargins()
        }
        if old.gageCount != new.gageCount {
            gages = StableGrid(SharedViewModel.shared.allLocations, id: \.id, coordinate: \.coordinate)
        }
        if areaRevision != layers.dataRevision {
            areaRevision = layers.dataRevision
            parking = StableGrid(layers.parking, id: \.id, coordinate: \.point.coordinate)
            replaceAreas()
        }
        if old.gageCount != new.gageCount || old.layersRevision != new.layersRevision {
            readyRect = .null
        }
        if !isFlying {
            lookAround()
        }
        refreshPins()
        matchSelection()
    }

    private static func configuration(for style: String) -> MKMapConfiguration {
        switch style {
        case "satellite": MKImageryMapConfiguration(elevationStyle: .realistic)
        case "hybrid": MKHybridMapConfiguration(elevationStyle: .realistic)
        default: MKStandardMapConfiguration(elevationStyle: .realistic)
        }
    }

    private func screenPoint(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        view.convert(coordinate, toPointTo: view)
    }

    private func layoutChanged() {
        guard view.bounds.width > 0, view.bounds.height > 0 else { return }
        updateMargins()
        if let waiting {
            self.waiting = nil
            waiting()
        }
    }

    private func updateMargins() {
        let margins = UIEdgeInsets(top: view.safeAreaInsets.top, left: contents.leadingInset,
                                   bottom: contents.bottomInset + view.safeAreaInsets.bottom, right: 0)
        // Setting these shifts the map, so only when they've really changed.
        if view.layoutMargins != margins {
            view.layoutMargins = margins
        }
    }

    // MARK: What the person does

    private func personMovedMap() {
        // They've read it, and are looking at something else now.
        hideNote()
        flight?.cancel()
        waiting = nil
        wantsUserLocation = false
        if isFlying {
            isFlying = false
            lookAround()
        }
        router?.mapMovedByUser()
    }

    /// Opening a pin is up to MapKit, which knows which one is under the finger. This is for everything else a tap can mean.
    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard let router, tap.state == .ended else { return }
        let point = tap.location(in: view)
        let tappedPin = pin(at: point)
        if tappedPin == nil, toggleNote(at: point) {
            // MapKit takes this for a tap on empty map, but what's open stays open.
            matchSelection()
            return
        }
        let closedNote = hideNote()
        guard let open = openAtTouch, open == router.openItem else { return }
        if let tappedPin {
            // Tapping what's already open means they want to get back to it.
            if tappedPin.item == open {
                router.returnToOpenItem()
            }
        } else if closedNote {
            // One thing at a time, starting with what's on top.
            matchSelection()
        } else {
            router.letGo()
        }
    }

    private func pin(at point: CGPoint) -> Pin? {
        var hit = view.hitTest(point, with: nil)
        while let current = hit {
            if let annotationView = current as? MKAnnotationView {
                return annotationView.annotation as? Pin
            }
            hit = current.superview
        }
        return nil
    }

    // MARK: Selection

    /// Makes the map's selection match what's open. It never works the other way around, except for a tap.
    ///
    /// Asks the router rather than `contents`, which can be a moment behind when they tap two pins quickly.
    private func matchSelection() {
        guard let router else { return }
        isMatching = true
        defer { isMatching = false }
        let selected = view.selectedAnnotations.compactMap { $0 as? Pin }
        guard let open = router.openItem, let pin = pins.values.first(where: { $0.item == open }) else {
            for pin in selected {
                view.deselectAnnotation(pin, animated: true)
            }
            return
        }
        if selected.first !== pin {
            view.selectAnnotation(pin, animated: true)
        }
    }

    // MARK: Pins

    /// Works out which gages and parking belong on the map, if the map has moved far enough to matter.
    private func lookAround() {
        guard view.bounds.width > 0 else { return }
        lookAround(in: view.visibleMapRect, distance: view.camera.centerCoordinateDistance)
    }

    private func lookAround(in rect: MKMapRect, distance: CLLocationDistance) {
        let exponent = squareExponent(for: rect.width / view.bounds.width)
        // Each limit is a little farther out for hiding than for showing, so nothing blinks right at the edge.
        let showsGages = distance < Self.gageDistance * (self.showsGages ? 1.15 : 1)
        let showsParking = layers.shown.contains(.parking) && distance < MapLayer.parking.visibleDistance * (self.showsParking ? 1.15 : 1)
        let showsAreas = layers.shown.contains(.access) && distance < MapLayer.access.visibleDistance * (self.showsAreas ? 1.15 : 1)

        guard !readyRect.contains(rect) || exponent != squareExponent
            || showsGages != self.showsGages || showsParking != self.showsParking || showsAreas != self.showsAreas else { return }
        squareExponent = exponent
        self.showsGages = showsGages
        self.showsParking = showsParking
        self.showsAreas = showsAreas
        readyRect = rect.insetBy(dx: -rect.width * 0.25, dy: -rect.height * 0.25)
        let size = pow(2, Double(exponent))
        nearbyGages = showsGages ? gages.items(in: readyRect, squareSize: size) : []
        nearbyParking = showsParking ? parking.items(in: readyRect, squareSize: size) : []
        placeAreas()
        refreshPins()
    }

    /// The size of the squares pins are thinned by, as a power of two. Holds on to the current size near a boundary.
    private func squareExponent(for scale: Double) -> Int {
        let exact = log2(max(1, scale * Self.spacing))
        if exact > Double(squareExponent) - 1.15, exact <= Double(squareExponent) + 0.15 {
            return squareExponent
        }
        return Int(exact.rounded(.up))
    }

    private func refreshPins() {
        var wanted: [PinSpec.ID: PinSpec] = [:]
        for spec in contents.pins {
            wanted[spec.id] = spec
        }
        for gage in nearbyGages where wanted[.gage(gage.id)] == nil && !savedGages.contains(gage.id) {
            wanted[.dot(gage.id)] = PinSpec(id: .dot(gage.id), coordinate: gage.coordinate, title: SiteName(raw: gage.name).title, look: .dot)
        }
        // The open one always has its pin.
        for spot in nearbyParking + [contents.openParking].compactMap({ $0 }) {
            wanted[.parking(spot.id)] = PinSpec(id: .parking(spot.id), coordinate: spot.point.coordinate,
                                                title: "\(spot.title) parking", look: .parking)
        }

        for (id, pin) in pins where wanted[id] == nil {
            fadeOut(pin)
        }
        var added: [Pin] = []
        for spec in wanted.values {
            if let pin = pins[spec.id] ?? comeBack(spec.id) {
                if pin.update(spec), let view = view.view(for: pin) {
                    configure(view, for: pin)
                }
            } else {
                let pin = Pin(spec)
                pins[spec.id] = pin
                added.append(pin)
            }
        }
        if !added.isEmpty {
            view.addAnnotations(added)
        }
    }

    private var savedGages: Set<String> {
        Set((SharedViewModel.shared.currentProfile?.gauges ?? []).map(\.id))
    }

    private func fadeOut(_ pin: Pin) {
        pins[pin.id] = nil
        leaving[pin.id] = pin
        guard let pinView = view.view(for: pin) else {
            finishLeaving(pin)
            return
        }
        pinView.isEnabled = false
        UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            pinView.alpha = 0
        } completion: { _ in
            self.finishLeaving(pin)
        }
    }

    private func finishLeaving(_ pin: Pin) {
        // It may have come back in the meantime.
        guard leaving[pin.id] === pin else { return }
        leaving[pin.id] = nil
        view.removeAnnotation(pin)
    }

    private func comeBack(_ id: PinSpec.ID) -> Pin? {
        guard let pin = leaving.removeValue(forKey: id) else { return nil }
        pins[id] = pin
        if let pinView = view.view(for: pin) {
            pinView.isEnabled = true
            UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                pinView.alpha = 1
            }
        }
        return pin
    }

    private func configure(_ view: MKAnnotationView, for pin: Pin) {
        view.canShowCallout = false
        view.isEnabled = true
        view.alpha = 1
        // MapKit would otherwise hide and show overlapping pins as the map moves. They're already thinned out.
        view.displayPriority = .required
        view.accessibilityLabel = pin.title
        view.accessibilityValue = nil

        switch pin.look {
        case .gage(let symbol, let color, let condition, let showsLabel):
            guard let marker = view as? MKMarkerAnnotationView else { return }
            marker.glyphImage = UIImage(systemName: symbol)
            marker.markerTintColor = UIColor(color)
            marker.titleVisibility = showsLabel ? .adaptive : .hidden
            marker.subtitleVisibility = .hidden
            marker.zPriority = MKAnnotationViewZPriority(rawValue: 800)
            marker.accessibilityValue = condition
        case .dot:
            (view as? PicturePinView)?.show(pictures.dot(self.view.traitCollection))
            view.zPriority = .min
        case .parking:
            (view as? PicturePinView)?.show(pictures.parking(self.view.traitCollection))
            view.zPriority = MKAnnotationViewZPriority(rawValue: 300)
        }
    }

    private func redrawPictures() {
        pictures.removeAll()
        for pin in pins.values {
            if let pinView = view.view(for: pin) {
                configure(pinView, for: pin)
            }
        }
    }

    // MARK: Access areas

    private func replaceAreas() {
        hideNote()
        view.removeOverlays(Array(areasOnMap))
        areasOnMap = []
        showsAreas = false
        notes = []
        // About 10 km across.
        let groups = Dictionary(grouping: layers.areas) { area in
            [Int((area.center.latitude * 10).rounded(.down)), Int((area.center.longitude * 10).rounded(.down)), area.note == nil ? 0 : 1]
        }
        areaGroups = groups.values.map { areas in
            let shapes = areas.map(\.mapPolygon)
            guard areas.first?.note != nil else { return MKMultiPolygon(shapes) }
            notes += zip(shapes, areas).compactMap { shape, area in area.note.map { (area: shape, text: $0) } }
            return NotedAreas(shapes)
        }
    }

    /// Shows the note of the area that was tapped, or hides it if it's already showing. Returns false if there's no note there.
    private func toggleNote(at point: CGPoint) -> Bool {
        var hit = view.hitTest(point, with: nil)
        while let current = hit {
            if current is AreaNoteView {
                return hideNote()
            }
            hit = current.superview
        }
        guard showsAreas else { return false }
        let coordinate = view.convert(point, toCoordinateFrom: view)
        let center = MKMapPoint(coordinate)
        let edge = MKMapPoint(view.convert(CGPoint(x: point.x + Self.areaReach, y: point.y), toCoordinateFrom: view))
        let reach = hypot(edge.x - center.x, edge.y - center.y)
        let finger = MKMapRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2)
        let tapped = notes
            .filter { $0.area.boundingMapRect.intersects(finger) }
            .map { (note: $0, distance: $0.area.distance(from: center)) }
            .filter { $0.distance <= reach }
            .min { $0.distance < $1.distance }?
            .note
        guard let (area, text) = tapped else { return false }
        let isShowing = note?.area === area
        hideNote()
        if !isShowing {
            let new = AreaNote(coordinate: coordinate, text: text, area: area)
            note = new
            view.addAnnotation(new)
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        return true
    }

    /// Returns whether there was one to hide.
    @discardableResult
    private func hideNote() -> Bool {
        guard let old = note else { return false }
        note = nil
        guard let noteView = view.view(for: old) else {
            view.removeAnnotation(old)
            return true
        }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            noteView.alpha = 0
        } completion: { _ in
            self.view.removeAnnotation(old)
        }
        return true
    }

    /// Adds the areas near the map and drops the ones far behind it. They aren't faded, because MapKit draws them all over
    /// again for every step of a fade.
    private func placeAreas() {
        guard showsAreas else {
            hideNote()
            view.removeOverlays(Array(areasOnMap))
            areasOnMap = []
            return
        }
        // Kept well past where they're added, so looking back and forth doesn't redraw them.
        let keepRect = readyRect.insetBy(dx: -readyRect.width, dy: -readyRect.height)
        let far = areasOnMap.filter { !$0.boundingMapRect.intersects(keepRect) }
        if !far.isEmpty {
            view.removeOverlays(Array(far))
            areasOnMap.subtract(far)
        }
        let new = areaGroups.filter { $0.boundingMapRect.intersects(readyRect) && !areasOnMap.contains($0) }
        if !new.isEmpty {
            // Under the labels, so names stay readable.
            view.addOverlays(new, level: .aboveRoads)
            areasOnMap.formUnion(new)
        }
    }
}

// MARK: - Moving

extension RiverMapController: MapMoving {
    func shows(_ coordinate: CLLocationCoordinate2D) -> Bool {
        guard view.bounds.width > 0 else { return false }
        return view.bounds.inset(by: view.layoutMargins).contains(screenPoint(for: coordinate))
    }

    func stop() {
        flight?.cancel()
        waiting = nil
        wantsUserLocation = false
        if isFlying {
            land()
        }
    }

    func go(to region: MKCoordinateRegion, duration: TimeInterval) {
        whenReady {
            self.fly([Leg(duration: duration, move: { $0.region = region })], to: nil)
        }
    }

    func go(to camera: MapCamera, by way: MapCamera?, duration: TimeInterval) {
        whenReady {
            let last = Leg(duration: duration, move: { $0.camera = Self.mapCamera(camera) })
            let first = way.map { way in Leg(duration: 0.8, move: { $0.camera = Self.mapCamera(way) }) }
            self.fly([first, last].compactMap { $0 }, to: camera)
        }
    }

    func goToUser(duration: TimeInterval) {
        whenReady {
            guard let coordinate = self.view.userLocation.location?.coordinate ?? LocationManager.shared.location else {
                // They may still be answering whether to share it.
                self.wantsUserLocation = true
                return
            }
            self.go(to: MapCamera(centerCoordinate: coordinate, distance: Self.userDistance), by: nil, duration: duration)
        }
    }

    private struct Leg {
        let duration: TimeInterval
        let move: (MKMapView) -> Void
    }

    private func whenReady(_ move: @escaping () -> Void) {
        flight?.cancel()
        wantsUserLocation = false
        if view.bounds.width > 0, view.bounds.height > 0 {
            waiting = nil
            move()
        } else {
            waiting = move
        }
    }

    private func fly(_ legs: [Leg], to destination: MapCamera?) {
        hideNote()
        flight?.cancel()
        isFlying = true
        flight = Task {
            for (index, leg) in legs.enumerated() {
                guard !Task.isCancelled else { return }
                if index == legs.count - 1, let destination {
                    // So the pins are fading in on the way there, not after a pause.
                    prepare(destination)
                }
                let isInstant = leg.duration == 0 || UIAccessibility.isReduceMotionEnabled
                if isInstant {
                    leg.move(view)
                } else {
                    UIView.animate(withDuration: leg.duration, delay: 0, options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]) {
                        leg.move(self.view)
                    }
                    try? await Task.sleep(for: .seconds(leg.duration))
                }
            }
            // Whatever interrupted this has already taken over.
            guard !Task.isCancelled else { return }
            land()
        }
    }

    private func prepare(_ destination: MapCamera) {
        let current = view.camera.centerCoordinateDistance
        guard current > 0, destination.distance > 0 else { return }
        let ratio = destination.distance / current
        let center = MKMapPoint(destination.centerCoordinate)
        // The sheet covers the bottom, so the target sits above the middle of the screen. Looking a bit wider covers that.
        let size = MKMapSize(width: view.visibleMapRect.width * ratio, height: view.visibleMapRect.height * ratio)
        let rect = MKMapRect(x: center.x - size.width / 2, y: center.y - size.height * 0.4, width: size.width, height: size.height)
        lookAround(in: rect, distance: destination.distance)
    }

    private func land() {
        isFlying = false
        settle()
    }

    private func settle() {
        router?.cameraSettled(MapCamera(centerCoordinate: view.camera.centerCoordinate, distance: view.camera.centerCoordinateDistance,
                                        heading: view.camera.heading, pitch: view.camera.pitch))
        lookAround()
    }

    private static func mapCamera(_ camera: MapCamera) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: camera.centerCoordinate, fromDistance: camera.distance, pitch: camera.pitch, heading: camera.heading)
    }
}

// MARK: - What MapKit reports

extension RiverMapController: MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        // A double tap moves the map without a drag. Anything with no recent touch wasn't them.
        if !isFlying, Date.now.timeIntervalSince(touches.lastTouch) < 0.5 {
            personMovedMap()
        }
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        guard !isFlying else { return }
        // Often enough that pins are waiting at the edges, but not on every frame.
        guard Date.now.timeIntervalSince(lastLook) > 0.12 else { return }
        lastLook = .now
        lookAround()
    }

    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        // Flights report this partway through too. Those settle when they land.
        if !isFlying {
            settle()
        }
    }

    func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
        // This is also called when the app selects a pin.
        guard !isMatching, let pin = annotation as? Pin, let router, router.openItem != pin.item else { return }
        router.openFromMap(pin.item)
    }

    func mapView(_ mapView: MKMapView, didDeselect annotation: MKAnnotation) {
        // MapKit does this for taps on empty map, and also for reasons of its own. If the page is still open once a tap has
        // had time to close it, the pin should still look open.
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            matchSelection()
        }
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if let note = annotation as? AreaNote {
            let noteView = mapView.dequeueReusableAnnotationView(withIdentifier: "note", for: note)
            noteView.alpha = 1
            (noteView as? AreaNoteView)?.show(note.text, at: screenPoint(for: note.coordinate), in: view.bounds.inset(by: view.layoutMargins))
            return noteView
        }
        guard let pin = annotation as? Pin else { return nil }
        let identifier = if case .gage = pin.look { "gage" } else { "picture" }
        let pinView = mapView.dequeueReusableAnnotationView(withIdentifier: identifier, for: pin)
        // An open gage pops up where its dot was. The rest fade in.
        (pinView as? MKMarkerAnnotationView)?.animatesWhenAdded = !pin.hasAppeared && pin.item == router?.openItem
        configure(pinView, for: pin)
        return pinView
    }

    func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
        for pinView in views {
            guard let pin = pinView.annotation as? Pin else {
                // Notes and their own location aren't something to open.
                pinView.isEnabled = false
                pinView.canShowCallout = false
                if let note = pinView.annotation as? AreaNote, !note.hasAppeared {
                    note.hasAppeared = true
                    pinView.alpha = 0
                    UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction]) {
                        pinView.alpha = 1
                    }
                }
                continue
            }
            guard !pin.hasAppeared else { continue }
            pin.hasAppeared = true
            if (pinView as? MKMarkerAnnotationView)?.animatesWhenAdded == true {
                continue
            }
            pinView.alpha = 0
            UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction]) {
                pinView.alpha = 1
            }
        }
        // A pin can only show as open once its view exists.
        matchSelection()
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let noted = overlay as? NotedAreas {
            return StripedAreasRenderer(areas: noted)
        }
        guard let areas = overlay as? MKMultiPolygon else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = MKMultiPolygonRenderer(multiPolygon: areas)
        let color = UIColor(MapLayer.color)
        renderer.fillColor = color.withAlphaComponent(0.3)
        renderer.strokeColor = color
        renderer.lineWidth = 1.5
        return renderer
    }

    func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
        if wantsUserLocation, userLocation.location != nil {
            goToUser(duration: 0.9)
        }
    }
}

extension RiverMapController: UIGestureRecognizerDelegate {
    /// These only listen, so they never get in the way of MapKit's own gestures.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
