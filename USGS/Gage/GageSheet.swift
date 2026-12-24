//
//  GageSheet.swift
//  USGS
//

import SwiftUI
import USGSShared

struct GageSheet: View {
    let id: String

    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(AppRouter.self) private var router
    @Environment(\.isSheetCompact) private var isCompact
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The reading in the hero and graph. Nil until the person chooses, which means the most important one.
    @State private var selectedCode: String?
    @State private var isHeroVisible = true

    private static let heroID = "hero"

    var body: some View {
        if let location = vm.gage(id) {
            VStack(spacing: 0) {
                header(for: location)
                ScrollViewReader { proxy in
                    ScrollView {
                        // Stacked, so the placeholder and the page cross-fade in place.
                        ZStack(alignment: .top) {
                            content(for: location, proxy: proxy)
                        }
                        .animation(.easeOut(duration: 0.3), value: location.statuses.isEmpty)
                        .animation(.easeOut(duration: 0.3), value: location.statistics == nil)
                    }
                }
                .shown(!isCompact)
                .overlay(alignment: .top) {
                    if isCompact {
                        compactReading(for: location)
                    }
                }
            }
        } else {
            VStack(alignment: .trailing) {
                CloseButton { router.close() }
                ContentUnavailableView("Gage not found", systemImage: "water.waves")
            }
            .padding(GageTheme.horizontalPadding)
        }
    }

    // MARK: Header

    private func header(for location: Location) -> some View {
        let isSaved = vm.savedGage(id) != nil

        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(location.displayTitle)
                    .font(.title2.bold())
                Text(location.displaySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(isCompact ? 1 : 2)
            .minimumScaleFactor(0.8)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                if isSaved {
                    Button {
                        router.modal = .widgetEditor(id)
                    } label: {
                        headerIcon("Edit widget", symbol: "widget.small")
                    }
                    Menu {
                        Button("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") {
                            location.openDirections()
                        }
                        Button("Rename gage", systemImage: "pencil") {
                            router.modal = .rename(id)
                        }
                        Divider()
                        Button("Remove from My Gages", systemImage: "star.slash", role: .destructive) {
                            router.remove(id)
                        }
                    } label: {
                        headerIcon("More", symbol: "ellipsis.circle")
                    }
                } else {
                    Button {
                        withAnimation {
                            router.saveGage(location)
                        }
                    } label: {
                        headerIcon("Add to My Gages", symbol: "star")
                    }
                }
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .padding(.top, -6)

            CloseButton { router.close() }
        }
        .padding(.horizontal, GageTheme.horizontalPadding)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    /// All the small sheet has room for.
    @ViewBuilder
    private func compactReading(for location: Location) -> some View {
        let statuses = location.statuses
        if let status = statuses.first(where: { $0.kind.code == selectedCode }) ?? statuses.first, let latest = status.latest {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(status.kind.formatWithUnit(latest.value))
                    .font(.title2.bold())
                    .monospacedDigit()
                    .layoutPriority(1)
                if !status.isStale, let trend = status.trend {
                    TrendLabel(trend: trend)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, GageTheme.horizontalPadding)
            .accessibilityElement(children: .combine)
        }
    }

    private func headerIcon(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    // MARK: Content

    @ViewBuilder
    private func content(for location: Location, proxy: ScrollViewProxy) -> some View {
        let statuses = location.statuses

        if let selected = statuses.first(where: { $0.kind.code == selectedCode }) ?? statuses.first {
            VStack(alignment: .leading, spacing: 20) {
                stories(for: location)

                // Nothing goes between the value, its graph and the list, so a tap's result is always in view.
                VStack(alignment: .leading, spacing: 8) {
                    GageHeroView(status: selected)
                        .id(Self.heroID)
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView(axis: .vertical)).minY >= 0 } action: { isHeroVisible = $0 }
                    GageOverviewGraph(status: selected)
                        .id(selected.kind.code)
                        .transition(.opacity)
                    if statuses.count > 1 {
                        VStack(spacing: 2) {
                            ForEach(statuses, id: \.kind.code) { status in
                                MetricRowView(status: status, isSelected: status.kind.code == selected.kind.code) {
                                    withAnimation(.snappy) {
                                        selectedCode = status.kind.code
                                        if !isHeroVisible {
                                            proxy.scrollTo(Self.heroID, anchor: .top)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, -12)
                        .sensoryFeedback(.selection, trigger: selectedCode)
                    }
                }

                details(for: location)
            }
            .padding(.horizontal, GageTheme.horizontalPadding)
            .padding(.top, 4)
            .padding(.bottom, 32)
            .transition(.opacity)
        } else if vm.loadStates[id] == .loading {
            GagePlaceholder()
                .padding(.top, 4)
                .transition(.opacity)
        } else {
            GageLoadStatus(state: vm.loadStates[id]) {
                vm.loadGage(location)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    /// What's next and how unusual it is, for the river as a whole. They don't change with the selected reading.
    @ViewBuilder
    private func stories(for location: Location) -> some View {
        let forecast = location.forecastStatus
        let lead = location.reportCardStatus
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))

        if forecast != nil || lead != nil {
            layout {
                if let forecast, let outlook = forecast.outlook {
                    ReportCard(report: .forecast(gage: id), tone: .forecast, headline: outlook.headline(for: forecast.kind),
                               detail: outlook.timing)
                }
                if let lead, let condition = lead.condition, let comparison = lead.comparison {
                    ReportCard(report: .reportCard(gage: id), tone: .reportCard(condition), headline: comparison.headline,
                               detail: comparison.date)
                }
            }
            // Makes a pair of cards the height of the taller one.
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func details(for location: Location) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let fetchedAt = location.fetchedAt {
                TimelineView(.periodic(from: .now, by: 60)) { _ in
                    ReportFact(label: "Last checked", value: fetchedAt.formatted(.relative(presentation: .named)))
                }
            }
            ReportFact(label: "USGS site", value: id)
            Button("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") {
                location.openDirections()
            }
            .frame(minHeight: 44)
        }
    }
}

@MainActor
private func previewSheet(_ location: Location, saved: Bool = true) -> some View {
    SharedViewModel.shared.currentProfile = saved ? Profile(gauges: [location], markers: []) : .empty
    return GageSheet(id: location.id)
        .environment(AppRouter())
}

private func sample(statistics: DailyStatistics?, fetchedAt: Date = .now) -> Location {
    var location = Location.sampleData
    location.statistics = statistics
    location.fetchedAt = fetchedAt
    return location
}

#Preview("With forecast") {
    previewSheet(.sampleWithForecast)
}

#Preview("With forecast, dark") {
    previewSheet(.sampleWithForecast)
        .preferredColorScheme(.dark)
}

#Preview("Largest text") {
    previewSheet(.sampleWithForecast)
        .dynamicTypeSize(.accessibility5)
}

#Preview("Old readings, no forecast") {
    previewSheet(sample(statistics: .sample))
}

#Preview("No past years to compare") {
    previewSheet(sample(statistics: .empty))
}
