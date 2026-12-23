//
//  GageHeaderView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import MapKit
import USGSShared

@Observable
final class MapPullTracker {
    static let openThreshold: CGFloat = 130

    private(set) var distance: CGFloat = 0
    private(set) var isArmed = false

    func update(_ newDistance: CGFloat) {
        if distance != newDistance {
            distance = newDistance
        }
        let armed = newDistance >= Self.openThreshold
        if armed != isArmed {
            isArmed = armed
        }
    }
}

struct GageHeaderView: View {
    let location: Location
    let pull: MapPullTracker?
    let transitionNamespace: Namespace.ID?
    let openMap: () -> Void

    @State private var camera: MapCameraPosition
    @State private var hasSettled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let wideDistance: CLLocationDistance = 60_000
    private static let settledDistance: CLLocationDistance = 6_000

    init(location: Location,
         pull: MapPullTracker? = nil,
         transitionNamespace: Namespace.ID? = nil,
         openMap: @escaping () -> Void = {}) {
        self.location = location
        self.pull = pull
        self.transitionNamespace = transitionNamespace
        self.openMap = openMap
        self._camera = State(initialValue: Self.camera(for: location, distance: Self.wideDistance))
    }

    private var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: location.location.latitude, longitude: location.location.longitude)
    }

    private var pullDistance: CGFloat {
        pull?.distance ?? 0
    }

    private var isArmed: Bool {
        pull?.isArmed ?? false
    }

    private var pullProgress: CGFloat {
        min(1, pullDistance / MapPullTracker.openThreshold)
    }

    private static func camera(for location: Location, distance: CLLocationDistance) -> MapCameraPosition {
        .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: location.location.latitude,
                                                                   longitude: location.location.longitude),
                          distance: distance))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            map
                .frame(height: GageTheme.mapHeight + pullDistance)
                .offset(y: -pullDistance)
                .padding(.bottom, -pullDistance)

            VStack(alignment: .leading, spacing: 4) {
                Text(location.displayTitle)
                    .font(.largeTitle.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text(location.displaySubtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, GageTheme.horizontalPadding)
            .padding(.top, -28)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
        .onAppear {
            guard !hasSettled else { return }
            hasSettled = true
            let settled = Self.camera(for: location, distance: Self.settledDistance)
            if reduceMotion {
                camera = settled
            } else {
                withAnimation(.easeInOut(duration: 1.6)) {
                    camera = settled
                }
            }
        }
    }

    @ViewBuilder
    private var map: some View {
        let base = SizedMapContainer {
            Map(position: $camera, interactionModes: []) {
                Marker(location.displayTitle, systemImage: "water.waves", coordinate: coordinate)
                    .tint(.blue)
            }
            .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        }
        .allowsHitTesting(false)
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color(uiColor: .systemBackground)], startPoint: .top, endPoint: .bottom)
                .frame(height: 90)
                .allowsHitTesting(false)
        }
        .overlay {
            Image(systemName: isArmed ? "map.fill" : "map")
                .font(.title2.weight(.semibold))
                .foregroundStyle(isArmed ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
                .frame(width: 56, height: 56)
                .background {
                    Circle().fill(isArmed ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.regularMaterial))
                }
                .scaleEffect(0.6 + 0.4 * pullProgress)
                .opacity(pullProgress)
                .animation(.snappy, value: isArmed)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: openMap)
        .accessibilityElement()
        .accessibilityLabel("Map of \(location.displayTitle)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Open map", openMap)

        if let transitionNamespace {
            base.matchedTransitionSource(id: "gage-map", in: transitionNamespace)
        } else {
            base
        }
    }
}

#Preview {
    ScrollView {
        GageHeaderView(location: .sampleData)
    }
    .ignoresSafeArea(edges: .top)
}
