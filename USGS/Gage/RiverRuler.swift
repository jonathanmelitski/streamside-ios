//
//  RiverRuler.swift
//  USGS
//

import SwiftUI
import USGSShared

/// The river's level as a filled bar, with one notch halfway up where it typically stands. As tall as it's given.
struct RiverRuler: View {
    let river: RiverLevel
    let condition: GageCondition
    var width: CGFloat = 8
    /// On a report's color it's drawn in white, since the page already is the color.
    var isOnColor = false

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .bottom) {
                isOnColor ? Color.white.opacity(0.25) : Color(uiColor: .tertiarySystemFill)
                (isOnColor ? Color.white : condition.color)
                    // Never quite empty, so the color always shows.
                    .frame(height: height * max(0.08, river.level))
                Rectangle()
                    .fill(isOnColor ? Color.black.opacity(0.6) : Color(uiColor: .systemBackground))
                    .frame(height: 2)
                    .offset(y: 1 - height / 2)
            }
        }
        .frame(width: width)
        .clipShape(RoundedRectangle(cornerRadius: width / 2, style: .continuous))
        .accessibilityHidden(true)
    }
}

#Preview {
    let metric = Location.sampleData.metrics.first(where: { $0.descriptor.code == "00060" })!
    let status = GageStatus(metric: metric, statistics: .sample)
    RiverRuler(river: RiverLevel(status: status)!, condition: status.condition!)
        .frame(height: 40)
        .padding()
}
