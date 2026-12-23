//
//  DashboardValueView.swift
//  USGS
//
//  Created by Jonathan Melitski on 1/12/26.
//

import SwiftUI
import USGSShared

struct DashboardValueView: View {
    let statistic: DashboardValueStatistic
    let status: GageStatus?

    private func valueText(for status: GageStatus) -> String? {
        let kind = status.kind
        switch statistic {
        case .current:
            return status.latest.map { kind.formatWithUnit($0.value) }
        case .change24h:
            guard let latest = status.latest else { return nil }
            let target = latest.date.addingTimeInterval(-24 * 60 * 60)
            guard let earlier = status.points.min(by: { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }),
                  abs(earlier.date.timeIntervalSince(target)) < 2 * 60 * 60 else { return nil }
            let change = latest.value - earlier.value
            let sign = change > 0 ? "+" : (change < 0 ? "\u{2212}" : "")
            return sign + kind.formatWithUnit(abs(change))
        case .high7d:
            return status.points.map(\.value).max().map(kind.formatWithUnit)
        case .low7d:
            return status.points.map(\.value).min().map(kind.formatWithUnit)
        case .typicalToday:
            return status.percentilesToday?.p50.map(kind.formatWithUnit)
        case .forecastHigh:
            return status.forecast.map(\.value).max().map(kind.formatWithUnit)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(statistic.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(status.flatMap(valueText(for:)) ?? "\u{2014}")
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            if let status {
                Text(status.kind.displayName)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
