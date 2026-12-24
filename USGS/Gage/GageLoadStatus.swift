//
//  GageLoadStatus.swift
//  USGS
//

import SwiftUI
import USGSShared

/// The shape of the gage page while it loads, so the real one lands in the same places.
struct GagePlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                block(height: 92, radius: 20)
                block(height: 92, radius: 20)
            }
            VStack(alignment: .leading, spacing: 8) {
                block(width: 96, height: 16)
                block(width: 200, height: 56)
                block(width: 112, height: 16)
                block(height: 206, radius: 12)
            }
        }
        .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.5]) { content, opacity in
            content.opacity(opacity)
        } animation: { _ in
            .easeInOut(duration: 0.9)
        }
        .padding(.horizontal, GageTheme.horizontalPadding)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading readings")
    }

    private func block(width: CGFloat? = nil, height: CGFloat, radius: CGFloat = 8) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(uiColor: .tertiarySystemFill))
            .frame(maxWidth: width ?? .infinity)
            .frame(height: height)
    }
}

/// Stands in for a gage's readings until there are some.
struct GageLoadStatus: View {
    let state: SharedViewModel.GageLoadState?
    let retry: () -> Void

    var body: some View {
        switch state {
        case .loading:
            ProgressView()
                .accessibilityLabel("Loading readings")
        case .failed:
            VStack(spacing: 8) {
                Text("Couldn\u{2019}t load readings")
                    .font(.subheadline)
                Button("Try Again", action: retry)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        case nil:
            Text("No recent readings")
                .font(.subheadline)
        }
    }
}
