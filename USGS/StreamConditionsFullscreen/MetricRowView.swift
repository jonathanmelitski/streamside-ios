//
//  MetricRowView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

struct MetricRowView: View {
    let status: GageStatus
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: status.kind.symbol)
                    .font(.body)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(status.kind.displayName)
                        .font(.body)
                        .foregroundStyle(.primary)
                    if let outlook = status.outlook {
                        Label(outlook.shortText, systemImage: outlook.symbol)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                if let latest = status.latest {
                    Text(status.kind.formatWithUnit(latest.value))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }

                indicator
                    .frame(width: 16)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(accessibilitySummary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var indicator: some View {
        if let condition = status.condition {
            ConditionDot(color: condition.color)
        } else if let trend = status.trend {
            Image(systemName: trend.symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var accessibilitySummary: String {
        [status.conditionLabel, status.trend?.label, status.outlook?.sentence].compactMap { $0 }.joined(separator: ", ")
    }
}

#Preview {
    let location = Location.sampleData
    VStack(spacing: 2) {
        ForEach(Array(location.metrics.enumerated()), id: \.offset) { index, metric in
            MetricRowView(status: GageStatus(metric: metric, statistics: .sample), isSelected: index == 0) {}
        }
    }
    .padding()
}
