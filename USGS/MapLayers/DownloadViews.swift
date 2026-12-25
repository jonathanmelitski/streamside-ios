//
//  DownloadViews.swift
//  USGS
//

import SwiftUI

/// The download's progress, at the top of the map.
struct DownloadStatus: View {
    let phase: MapLayerStore.Phase
    let cancel: () -> Void
    let retry: () -> Void
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            if phase != .idle {
                capsule
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.35), value: phase)
    }

    private var capsule: some View {
        HStack(spacing: 12) {
            symbol
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text("New York")
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)

            switch phase {
            case .downloading(let fraction) where fraction < 1:
                closeButton("Cancel download", action: cancel)
            case .failed:
                Button("Try again", action: retry)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                closeButton("Dismiss", action: dismiss)
            default:
                EmptyView()
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, phase == .finished || phase == .downloading(1) ? 20 : 4)
        .frame(minHeight: 56)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private var message: String {
        switch phase {
        case .idle, .downloading: "Downloading"
        case .finished: "Downloaded"
        case .failed: "Couldn't download"
        }
    }

    @ViewBuilder
    private var symbol: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .downloading(let fraction):
            Circle()
                .stroke(MapLayer.color.opacity(0.2), lineWidth: 3)
                .overlay {
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(MapLayer.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.smooth, value: fraction)
                }
                .padding(2)
                .accessibilityElement()
                .accessibilityLabel("Downloading")
                .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
        case .finished:
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(MapLayer.color)
                .accessibilityHidden(true)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
        }
    }

    private func closeButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: "xmark", action: action)
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

#Preview("Status") {
    VStack(spacing: 24) {
        DownloadStatus(phase: .downloading(0.4), cancel: {}, retry: {}, dismiss: {})
        DownloadStatus(phase: .finished, cancel: {}, retry: {}, dismiss: {})
        DownloadStatus(phase: .failed, cancel: {}, retry: {}, dismiss: {})
    }
}
