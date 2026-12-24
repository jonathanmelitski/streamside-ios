//
//  HomeMapView.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

struct HomeMapView: View {
    let bottomInset: CGFloat
    let leadingInset: CGFloat

    private enum Item: Hashable {
        case gage(String)
        case place(UUID)
    }

    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(AppRouter.self) private var router
    @Namespace private var mapScope
    /// Unsaved gages in view.
    @State private var catalog: [BasicLocation] = []
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var cameraDistance: CLLocationDistance = .infinity

    @AppStorage("annotationSize") private var annotationSize = 24
    @AppStorage("labelsOn") private var showLabels = true
    @AppStorage("showFavoritedGauges") private var showGages = true
    @AppStorage("mapStyle") private var mapStyle = "standard"

    /// Beyond this, dots would cover the map without telling the person anything.
    private static let catalogDistance: CLLocationDistance = 1_000_000
    private static let catalogLimit = 150

    private var style: MapStyle {
        switch mapStyle {
        case "satellite": .imagery(elevation: .realistic)
        case "hybrid": .hybrid(elevation: .realistic)
        default: .standard(elevation: .realistic)
        }
    }

    private var isPlacingPin: Bool {
        router.route == .placingPin
    }

    /// Follows the sheet, so the map and the sheet can't disagree about what's selected.
    private var selection: Binding<Item?> {
        Binding(get: {
            if let id = router.route.gageID { return .gage(id) }
            if case .place(let id) = router.route { return .place(id) }
            return nil
        }, set: { item in
            guard !isPlacingPin else { return }
            switch item {
            case .gage(let id):
                if let location = vm.gage(id) ?? catalog.first(where: { $0.id == id }).map({ Location($0) }) {
                    router.openGage(location, fromMap: true)
                }
            case .place(let id):
                router.openPlace(id, fromMap: true)
            case nil:
                break
            }
        })
    }

    var body: some View {
        @Bindable var router = router

        GeometryReader { geometry in
            MapReader { proxy in
                map(position: $router.position)
                    .onMapCameraChange(frequency: .onEnd) { context in
                        router.cameraSettled(context.camera)
                        if router.position.positionedByUser {
                            router.mapMovedByUser()
                        }
                        visibleRegion = context.region
                        cameraDistance = context.camera.distance
                        updateCatalog()
                        if isPlacingPin {
                            updateCrosshair(proxy: proxy, geometry: geometry)
                        }
                    }
                    .onChange(of: router.position.positionedByUser) { _, byUser in
                        if byUser {
                            router.mapMovedByUser()
                        }
                    }
                    .onChange(of: isPlacingPin) { _, isPlacing in
                        if isPlacing {
                            updateCrosshair(proxy: proxy, geometry: geometry)
                        }
                    }
                    .onChange(of: vm.allLocations.count) {
                        updateCatalog()
                    }
                    .onChange(of: vm.currentProfile?.gauges.count) {
                        updateCatalog()
                    }
            }

            if isPlacingPin {
                Crosshair()
                    .position(crosshairPoint(in: geometry.size))
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) {
            controls
                .padding(.trailing, 12)
                .padding(.top, 8)
        }
        .mapScope(mapScope)
    }

    // MARK: Map

    private func map(position: Binding<MapCameraPosition>) -> some View {
        Map(position: position, selection: selection, scope: mapScope) {
            UserAnnotation()

            ForEach(catalog) { gage in
                Annotation(SiteName(raw: gage.name).title, coordinate: gage.coordinate, anchor: .center) {
                    CatalogDot()
                }
                .annotationTitles(.hidden)
                .tag(Item.gage(gage.id))
            }

            ForEach(savedGages) { gage in
                Marker(gage.displayTitle, systemImage: gage.primaryStatus?.trend?.symbol ?? "water.waves", coordinate: gage.coordinate)
                    .tint(gage.primaryStatus?.condition?.color ?? .gray)
                    .annotationTitles(showLabels ? .automatic : .hidden)
                    .tag(Item.gage(gage.id))
            }

            if let selected = selectedUnsavedGage {
                Marker(selected.displayTitle, systemImage: "water.waves", coordinate: selected.coordinate)
                    .tint(selected.primaryStatus?.condition?.color ?? .gray)
                    .tag(Item.gage(selected.id))
            }

            ForEach(vm.currentProfile?.markers ?? []) { place in
                Annotation(place.displayName, coordinate: place.location) {
                    PlaceIcon(place: place, size: CGFloat(annotationSize))
                }
                .annotationTitles(showLabels ? .automatic : .hidden)
                .tag(Item.place(place.id))
            }
        }
        .mapStyle(style)
        .mapControls {}
        .safeAreaPadding(.bottom, bottomInset)
        .safeAreaPadding(.leading, leadingInset)
    }

    private var savedGages: [Location] {
        let gages = vm.currentProfile?.gauges ?? []
        // The open gage always has its pin, even with saved gages turned off.
        return showGages ? gages : gages.filter { $0.id == router.route.gageID }
    }

    private var selectedUnsavedGage: Location? {
        guard let id = router.route.gageID, vm.savedGage(id) == nil else { return nil }
        return vm.previews[id]
    }

    private func updateCatalog() {
        guard let visibleRegion, cameraDistance < Self.catalogDistance else {
            catalog = []
            return
        }
        let center = visibleRegion.center
        let halfHeight = visibleRegion.span.latitudeDelta / 2
        let halfWidth = visibleRegion.span.longitudeDelta / 2
        let saved = Set((vm.currentProfile?.gauges ?? []).map(\.id))
        let inView = vm.allLocations.filter {
            abs($0.geo.latitude - center.latitude) <= halfHeight
                && abs($0.geo.longitude - center.longitude) <= halfWidth
                && !saved.contains($0.id)
        }
        guard inView.count > Self.catalogLimit else {
            catalog = inView
            return
        }
        let nearest = inView
            .map { (gage: $0, distance: hypot($0.geo.latitude - center.latitude, $0.geo.longitude - center.longitude)) }
            .sorted(by: { $0.distance < $1.distance })
            .prefix(Self.catalogLimit)
        catalog = nearest.map(\.gage)
    }

    // MARK: Placing a pin

    /// The middle of what's visible above the lowered sheet.
    private func crosshairPoint(in size: CGSize) -> CGPoint {
        let covered = bottomInset > 0 ? SheetStop.peekHeight : 0
        return CGPoint(x: leadingInset + (size.width - leadingInset) / 2, y: (size.height - covered) / 2)
    }

    private func updateCrosshair(proxy: MapProxy, geometry: GeometryProxy) {
        let origin = geometry.frame(in: .global).origin
        let point = crosshairPoint(in: geometry.size)
        router.crosshair = proxy.convert(CGPoint(x: origin.x + point.x, y: origin.y + point.y), from: .global)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                Menu {
                    Picker("Map style", selection: $mapStyle) {
                        Text("Standard").tag("standard")
                        Text("Satellite").tag("satellite")
                        Text("Hybrid").tag("hybrid")
                    }
                    Toggle("Saved gages", isOn: $showGages)
                    Toggle("Labels", isOn: $showLabels)
                    ControlGroup("Place size") {
                        Button("Smaller", systemImage: "minus") {
                            annotationSize = max(16, annotationSize - 4)
                        }
                        Button("Larger", systemImage: "plus") {
                            annotationSize = min(48, annotationSize + 4)
                        }
                    }
                } label: {
                    Label("Map options", systemImage: "square.3.layers.3d")
                        .frame(width: 44, height: 44)
                }
                Divider().frame(width: 28)
                Button {
                    router.showUserLocation()
                } label: {
                    Label("My location", systemImage: "location")
                        .frame(width: 44, height: 44)
                }
                if router.hasPanned, router.route.gageID != nil {
                    Divider().frame(width: 28)
                    Button {
                        router.recenter()
                    } label: {
                        Label("Back to gage", systemImage: "scope")
                            .frame(width: 44, height: 44)
                    }
                }
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(.primary)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)

            // Appears only while the map is turned.
            MapCompass(scope: mapScope)
        }
        .animation(.snappy, value: router.hasPanned)
    }
}

private struct CatalogDot: View {
    var body: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
            .frame(width: 32, height: 32)
            .contentShape(Circle())
    }
}

struct PlaceIcon: View {
    let place: UserSavedCoordinate
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [place.color.toSwiftUIColor.mix(with: .white, by: 0.3), place.color.toSwiftUIColor],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: place.iconString)
                    .font(.system(size: size * 0.5))
                    .foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
    }
}

private struct Crosshair: View {
    var body: some View {
        Image(systemName: "plus")
            .font(.title.weight(.medium))
            .foregroundStyle(.red)
            .padding(12)
            .background(.regularMaterial, in: Circle())
            .accessibilityHidden(true)
    }
}
