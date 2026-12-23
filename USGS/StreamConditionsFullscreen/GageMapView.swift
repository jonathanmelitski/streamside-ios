//
//  GageMapView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import MapKit
import USGSShared

struct GageMapView: View {
    let location: Location

    @Environment(\.dismiss) private var dismiss
    @State private var showsImagery = false

    private var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: location.location.latitude, longitude: location.location.longitude)
    }

    var body: some View {
        NavigationStack {
            SizedMapContainer {
                Map(initialPosition: .camera(MapCamera(centerCoordinate: coordinate, distance: 6_000))) {
                    Marker(location.displayTitle, systemImage: "water.waves", coordinate: coordinate)
                        .tint(.blue)
                    UserAnnotation()
                }
                .mapStyle(showsImagery ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic))
                .mapControls {
                    MapUserLocationButton()
                    MapPitchToggle()
                    MapCompass()
                    MapScaleView()
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(location.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        withAnimation {
                            showsImagery.toggle()
                        }
                    } label: {
                        Label(showsImagery ? "Show map" : "Show satellite",
                              systemImage: showsImagery ? "map" : "globe.americas.fill")
                    }
                    Button {
                        openInMaps()
                    } label: {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                    }
                }
            }
        }
    }

    private func openInMaps() {
        let item: MKMapItem
        if #available(iOS 26, *) {
            item = MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
        } else {
            item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        }
        item.name = location.displayTitle
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}

#Preview {
    GageMapView(location: .sampleData)
}
