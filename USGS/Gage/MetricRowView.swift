//
//  MetricRowView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

/// One reading in the list that switches the value and graph above it. Tinted when it's the one showing.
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
                Text(status.kind.displayName)
                    .font(.body)
                Spacer(minLength: 8)
                if let latest = status.latest {
                    Text(status.kind.formatWithUnit(latest.value))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                }
                Circle()
                    .fill(status.condition?.color ?? .clear)
                    .frame(width: 8, height: 8)
            }
            .foregroundStyle(.primary)
            .padding(12)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue([status.conditionLabel, status.trend?.label].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
