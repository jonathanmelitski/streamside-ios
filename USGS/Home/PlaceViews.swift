//
//  PlaceViews.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

/// Shown in the lowered sheet while the map moves under the crosshair.
struct PlacePinControls: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(spacing: 12) {
            Text("Move the map to the spot")
                .font(.headline)
            HStack(spacing: 12) {
                Button {
                    router.close()
                } label: {
                    Text("Cancel").frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                Button {
                    router.savePin()
                } label: {
                    Text("Save place").frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, GageTheme.horizontalPadding)
        .padding(.top, 20)
    }
}

struct PlaceSheet: View {
    let id: UUID

    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(AppRouter.self) private var router
    @Environment(\.isSheetCompact) private var isCompact

    var body: some View {
        if let place = vm.currentProfile?.markers.first(where: { $0.id == id }) {
            VStack(spacing: 0) {
                HStack {
                    Button("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") {
                        MKMapItem.openDirections(to: place.location, name: place.displayName)
                    }
                    .frame(minHeight: 44)
                    Spacer()
                    CloseButton { router.close() }
                }
                CoordinateDetailView(coordinate: place) {
                    router.close()
                }
                .shown(!isCompact)
                .overlay(alignment: .topLeading) {
                    if isCompact {
                        Text(place.displayName)
                            .font(.title2.bold())
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, GageTheme.horizontalPadding)
            .padding(.top, 20)
            .padding(.bottom, 16)
        } else {
            Color.clear
        }
    }
}
