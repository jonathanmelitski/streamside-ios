//
//  GageHeroView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

struct GageHeroView: View {
    let status: GageStatus
    var showsName = true

    @ScaledMetric(relativeTo: .largeTitle) private var numeralSize: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsName {
                Text(status.kind.displayName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if let latest = status.latest {
                HStack(alignment: .firstTextBaseline, spacing: status.kind.unitAttached ? 2 : 6) {
                    Text(status.kind.format(latest.value))
                        .font(.system(size: numeralSize, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: latest.value))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    if !status.kind.unit.isEmpty {
                        Text(status.kind.unit)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(status.kind.displayName), \(status.kind.formatWithUnit(latest.value))")

                HStack(spacing: 16) {
                    if let condition = status.condition, let label = status.conditionLabel {
                        HStack(spacing: 8) {
                            ConditionDot(color: condition.color)
                            Text(label)
                        }
                    }
                    if let trend = status.trend {
                        Label(trend.label, systemImage: trend.symbol)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.headline)

                if let outlook = status.outlook {
                    ForecastOutlookLabel(outlook: outlook)
                }

                if status.isStale {
                    StaleReadingLabel(date: latest.date)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StaleReadingLabel: View {
    let date: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            Label("Last reading \(date.formatted(.relative(presentation: .named)))", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .font(.footnote)
    }
}

#Preview {
    let metric = Location.sampleData.metrics.first(where: { $0.descriptor.code == "00060" })!
    GageHeroView(status: GageStatus(metric: metric, statistics: .sample))
        .padding()
}
