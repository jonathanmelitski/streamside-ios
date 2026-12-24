//
//  ForecastViews.swift
//  USGS
//

import SwiftUI
import USGSShared

struct ForecastOutlookLabel: View {
    let outlook: ForecastOutlook

    var body: some View {
        Label(outlook.sentence, systemImage: outlook.symbol)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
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
