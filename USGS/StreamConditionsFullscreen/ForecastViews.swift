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

/// Sits in the top right of a graph, only when that reading has a forecast.
struct ForecastToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle("Forecast", systemImage: "chart.line.uptrend.xyaxis", isOn: $isOn)
            .toggleStyle(.button)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .sensoryFeedback(.selection, trigger: isOn)
    }
}
