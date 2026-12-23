//
//  LayoutItemView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

extension LayoutItem.Kind {
    var title: String {
        switch self {
        case .overview: "Overview"
        case .reading: "Reading"
        case .graph: "Graph"
        case .value: "Value"
        case .heading: "Heading"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "rectangle.grid.1x2"
        case .reading: "textformat.123"
        case .graph: "chart.xyaxis.line"
        case .value: "number"
        case .heading: "textformat"
        }
    }
}

struct LayoutItemView: View {
    let item: LayoutItem
    let location: Location
    let statistics: DailyStatistics?
    let defaultStatistic: DashboardValueStatistic
    let canEdit: Bool
    let isEditing: Bool
    var enterEditing: () -> Void = {}
    var edit: () -> Void = {}
    var remove: () -> Void = {}
    var beginDrag: () -> Void = {}
    var saveShowsForecast: (Bool) -> Void = { _ in }

    /// Holds the choice for gages that aren't saved, whose layout can't be written.
    @State private var forecastOverride: Bool?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showsForecast: Binding<Bool> {
        Binding(get: { forecastOverride ?? item.showsForecast ?? true }, set: { new in
            withAnimation(.snappy) {
                forecastOverride = new
                if canEdit {
                    saveShowsForecast(new)
                }
            }
        })
    }

    var body: some View {
        let base = content
            .onChange(of: item.showsForecast) { forecastOverride = nil }
            .allowsHitTesting(!isEditing)
            .padding(isEditing ? 10 : 0)
            .background {
                if isEditing {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemBackground))
                }
            }
            .overlay(alignment: .topLeading) {
                if isEditing {
                    Button(action: remove) {
                        Image(systemName: "minus.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color(uiColor: .systemGray))
                    }
                    .buttonStyle(.plain)
                    .offset(x: -10, y: -10)
                    .accessibilityLabel("Remove \(accessibilityName)")
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .modifier(Wiggle(isActive: isEditing && !reduceMotion, seed: item.id.hashValue))
            .contentShape(Rectangle())

        if isEditing {
            base
                .onTapGesture(perform: edit)
                .onDrag {
                    beginDrag()
                    return NSItemProvider(object: item.id.uuidString as NSString)
                }
                .accessibilityAction(named: "Edit", edit)
                .accessibilityAction(named: "Remove", remove)
        } else if canEdit {
            base
                .onLongPressGesture(minimumDuration: 0.5, perform: enterEditing)
                .accessibilityAction(named: "Edit page", enterEditing)
        } else {
            base
        }
    }

    private var accessibilityName: String {
        if let code = item.metricCode, let status = location.status(forCode: code, statistics: statistics) {
            return "\(status.kind.displayName) \(item.kind.title.lowercased())"
        }
        return item.title ?? item.kind.title
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .overview:
            OverviewBlockView(location: location, statistics: statistics, showsForecast: showsForecast)
        case .heading:
            VStack(alignment: .leading, spacing: 12) {
                if !isEditing {
                    Divider()
                }
                Label(item.title ?? "Section", systemImage: item.icon ?? "text.alignleft")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .reading, .graph, .value:
            if let status = location.status(forCode: item.metricCode, statistics: statistics,
                                            includesForecast: item.kind == .value || showsForecast.wrappedValue), status.latest != nil {
                switch item.kind {
                case .reading:
                    GageHeroView(status: status)
                case .graph:
                    VStack(alignment: .leading, spacing: 0) {
                        Text(status.kind.displayName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        GageOverviewGraph(status: status, options: item.graph ?? GraphOptions(),
                                          forecastToggle: location.hasForecast(forCode: item.metricCode) ? showsForecast : nil)
                    }
                default:
                    // Without a forecast, a "Forecast high" block falls back to its default value.
                    let chosen = item.statistic == .forecastHigh && status.forecast.isEmpty ? nil : item.statistic
                    DashboardValueView(statistic: chosen ?? defaultStatistic, status: status)
                }
            } else {
                Text("No recent reading")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct Wiggle: ViewModifier {
    let isActive: Bool
    let seed: Int

    func body(content: Content) -> some View {
        if isActive {
            let phase = Double(abs(seed % 1000)) / 1000 * .pi * 2
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                content.rotationEffect(.degrees(sin(time * 2 * .pi * 2.2 + phase) * 0.8))
            }
        } else {
            content
        }
    }
}
