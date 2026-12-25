//
//  ParkingSheet.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

struct ParkingSheet: View {
    let spot: ParkingSpot

    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(AppRouter.self) private var router
    @Environment(\.isSheetCompact) private var isCompact
    @State private var hasCopied = false

    /// Any farther and the river there says little about the river here.
    private static let gageRange: CLLocationDistance = 25_000

    var body: some View {
        page
            .directionsBar {
                MKMapItem.openDirections(to: spot.point.coordinate, name: "\(spot.title) parking")
            }
    }

    private var page: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let notice = spot.permitNotice {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.medium))
                            .symbolRenderingMode(.multicolor)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    if let gage = nearestGage {
                        Button {
                            router.openGage(gage)
                        } label: {
                            GageRow(location: gage)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    details
                }
                .padding(.horizontal, GageTheme.horizontalPadding)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
            .shown(!isCompact)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(spot.title)
                    .font(.title2.bold())
                    .lineLimit(isCompact ? 1 : 2)
                HStack(spacing: 4) {
                    Text("Parking")
                    if isCompact, spot.permitNotice != nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Permit may be required")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .minimumScaleFactor(0.8)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            CloseButton { router.closeParking() }
        }
        .padding(.horizontal, GageTheme.horizontalPadding)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let agency = spot.agency {
                ReportFact(label: "Managed by", value: agency)
            }
            if let comments = spot.comments, spot.permitNotice == nil {
                ReportFact(label: "Notes", value: comments)
            }
            Button {
                UIPasteboard.general.string = coordinates
                withAnimation { hasCopied = true }
            } label: {
                ReportFact(label: "Coordinates", value: hasCopied ? "Copied" : coordinates)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Copies")
            .sensoryFeedback(.success, trigger: hasCopied) { _, new in new }
            .task(id: hasCopied) {
                guard hasCopied else { return }
                try? await Task.sleep(for: .seconds(1.5))
                withAnimation { hasCopied = false }
            }
        }
    }

    private var coordinates: String {
        String(format: "%.5f, %.5f", spot.point.latitude, spot.point.longitude)
    }

    private var nearestGage: Location? {
        (vm.currentProfile?.gauges ?? [])
            .map { (gage: $0, distance: $0.coordinate.distance(to: spot.point.coordinate)) }
            .filter { $0.distance < Self.gageRange }
            .min(by: { $0.distance < $1.distance })?
            .gage
    }
}

@MainActor
private func previewSheet(_ spot: ParkingSpot, near gage: Location? = nil) -> some View {
    SharedViewModel.shared.currentProfile = Profile(gauges: gage.map { [$0] } ?? [], markers: [])
    return ParkingSheet(spot: spot)
        .environment(AppRouter())
}

#Preview("Permit") {
    previewSheet(ParkingSpot(id: "1", water: "Neversink River", agency: "NYC Environmental Protection",
                             comments: "A NYC Environmental Protection access permit may be required",
                             point: MapPoint(CLLocationCoordinate2D(latitude: 41.85, longitude: -74.58))))
}

#Preview("Near a gage") {
    previewSheet(ParkingSpot(id: "2", water: "Beaver Kill", agency: "NYS DEC – Public Fishing Rights", comments: nil,
                             point: MapPoint(Location.sampleWithForecast.coordinate)), near: .sampleWithForecast)
}
