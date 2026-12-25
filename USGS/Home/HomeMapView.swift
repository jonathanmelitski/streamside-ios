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

    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(AppRouter.self) private var router
    private let layers = MapLayerStore.shared
    @State private var controller = RiverMapController()

    @AppStorage("labelsOn") private var showLabels = true
    @AppStorage("showFavoritedGauges") private var showGages = true
    @AppStorage("mapStyle") private var mapStyle = "standard"

    private var isDownloading: Bool {
        if case .downloading = layers.phase { true } else { false }
    }

    var body: some View {
        RiverMap(controller: controller, contents: contents)
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                controls
                    .padding(.trailing, 12)
                    .padding(.top, 8)
            }
            .overlay(alignment: .top) {
                DownloadStatus(phase: layers.phase) {
                    router.cancelDownload()
                } retry: {
                    router.retryDownload()
                } dismiss: {
                    layers.dismissStatus()
                }
                .padding(.leading, leadingInset)
                .padding(.top, 8)
            }
            .sensoryFeedback(.success, trigger: layers.phase) { _, new in new == .finished }
    }

    // MARK: Map

    private var contents: MapContents {
        MapContents(pins: pins, openItem: router.openItem, openParking: router.isParkingOpen ? router.parking : nil,
                    style: mapStyle, bottomInset: bottomInset, leadingInset: leadingInset,
                    gageCount: vm.allLocations.count, layersRevision: layers.revision)
    }

    private var pins: [PinSpec] {
        var gages = vm.currentProfile?.gauges ?? []
        if let id = router.route.gageID {
            // The open gage always has its pin, even with saved gages turned off.
            if !showGages {
                gages = gages.filter { $0.id == id }
            }
            if !gages.contains(where: { $0.id == id }), let preview = vm.previews[id] {
                gages.append(preview)
            }
        } else if !showGages {
            gages = []
        }
        return gages.map { gage in
            let status = gage.primaryStatus
            return PinSpec(id: .gage(gage.id), coordinate: gage.coordinate, title: gage.displayTitle,
                           look: .gage(symbol: status?.trend?.symbol ?? "water.waves", color: status?.condition?.color ?? .gray,
                                       condition: status?.conditionLabel, showsLabel: showLabels))
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                Menu {
                    Section("New York only") {
                        ForEach(MapLayer.allCases) { layer in
                            Toggle(layer.name, systemImage: layer.symbol, isOn: Binding(get: {
                                layers.shown.contains(layer)
                            }, set: {
                                router.setLayer(layer, isOn: $0)
                            }))
                        }
                        .disabled(isDownloading)
                    }
                    Picker("Map style", selection: $mapStyle) {
                        Text("Standard").tag("standard")
                        Text("Satellite").tag("satellite")
                        Text("Hybrid").tag("hybrid")
                    }
                    Toggle("Saved gages", isOn: $showGages)
                    Toggle("Labels", isOn: $showLabels)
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
                if router.hasPanned, router.isParkingOpen || router.route.gageID != nil {
                    Divider().frame(width: 28)
                    Button {
                        router.recenter()
                    } label: {
                        Label(router.isParkingOpen ? "Back to parking" : "Back to gage", systemImage: "scope")
                            .frame(width: 44, height: 44)
                    }
                }
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(.primary)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)

            // Appears only while the map is turned.
            RiverMapCompass(controller: controller)
                .fixedSize()
        }
        .animation(.snappy, value: router.hasPanned)
    }
}
