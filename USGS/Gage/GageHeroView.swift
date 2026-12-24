//
//  GageHeroView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

/// The selected reading's current value.
struct GageHeroView: View {
    let status: GageStatus

    @ScaledMetric(relativeTo: .largeTitle) private var numeralSize: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(status.kind.displayName)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            if let latest = status.latest {
                HStack(alignment: .firstTextBaseline, spacing: status.kind.unitAttached ? 2 : 6) {
                    Text(status.kind.format(latest.value))
                        .font(.system(size: numeralSize, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: latest.value))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    if !status.kind.unit.isEmpty {
                        Text(status.kind.unit)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(status.kind.formatWithUnit(latest.value))
                .accessibilityValue(status.conditionLabel ?? "")

                if status.isStale {
                    StaleReadingLabel(date: latest.date)
                } else if let trend = status.trend {
                    TrendLabel(trend: trend)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TrendLabel: View {
    let trend: GageTrend

    var body: some View {
        // Not a Label, which lists stretch to line its icon up with other rows.
        HStack(spacing: 4) {
            Image(systemName: trend.symbol)
            Text(trend.label)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

struct StaleReadingLabel: View {
    let date: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            Text("Last reading \(date.formatted(.relative(presentation: .named)))")
                .foregroundStyle(.orange)
        }
        .font(.subheadline)
    }
}

#Preview {
    let metric = Location.sampleData.metrics.first(where: { $0.descriptor.code == "00060" })!
    GageHeroView(status: GageStatus(metric: metric, statistics: .sample))
        .padding()
}
