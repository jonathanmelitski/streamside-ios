//
//  GageRow.swift
//  USGS
//

import SwiftUI
import USGSShared

struct GageRow: View {
    let location: Location

    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let rulerWidth: CGFloat = 8

    var body: some View {
        let status = location.primaryStatus
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))

        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(location.displayTitle)
                    .font(.headline)
                Text(location.displaySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            reading(for: status)
                .layoutPriority(1)
        }
        // The space stays when there's no ruler, so names line up.
        .padding(.leading, Self.rulerWidth + 12)
        // An overlay takes the height of the text, so the ruler always matches its row.
        .overlay(alignment: .leading) {
            if let status, let river = RiverLevel(status: status), let condition = status.condition {
                RiverRuler(river: river, condition: condition, width: Self.rulerWidth)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .accessibilityElement(children: .combine)
        .accessibilityValue(status?.conditionLabel ?? "")
    }

    @ViewBuilder
    private func reading(for status: GageStatus?) -> some View {
        if let status, let latest = status.latest {
            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                Text(status.kind.formatWithUnit(latest.value))
                    .font(.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: latest.value))
                if status.isStale {
                    Text(latest.date.formatted(.relative(presentation: .named)))
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                } else if let trend = status.trend {
                    TrendLabel(trend: trend)
                }
            }
            .lineLimit(1)
        } else if vm.loadStates[location.id] == .loading {
            ProgressView()
        } else {
            Text("No recent readings")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    List {
        GageRow(location: .sampleWithForecast)
        GageRow(location: .sampleData)
    }
    .listStyle(.plain)
}
