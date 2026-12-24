//
//  StreamConditionsFullscreenView.swift
//  USGS
//
//  Created by Jonathan Melitski on 5/29/25.
//

import SwiftUI
import USGSShared

struct StreamConditionsFullscreenView: View {
    let viewContext: ViewContext

    @ObservedObject var vm = SharedViewModel.shared

    /// The gage as it was when removed from My Gages on this page. Keeps its layout on screen until the page closes.
    @State private var removedGage: Location?

    @State private var editingWidget = false
    @State private var renaming = false
    @State private var isEditingLayout = false
    @State private var editingItem: LayoutItem?
    @State private var editingSection: LayoutSection?
    @State private var confirmingReset = false
    @State private var mapPull = MapPullTracker()
    @State private var showingMap = false
    @Namespace private var mapTransition

    init(context: ViewContext) {
        self.viewContext = context
    }

    enum ViewContext {
        case favorite(id: String)
        case search(location: Location)
    }

    private var locationId: String {
        switch viewContext {
        case .favorite(let id): id
        case .search(let location): location.id
        }
    }

    private var savedLocation: Location? {
        vm.currentProfile?.gauges.first(where: { $0.id == locationId })
    }

    private var location: Location? {
        if let savedLocation {
            return savedLocation
        }
        if let removedGage {
            var current = vm.previews[removedGage.id] ?? removedGage
            current.settings = removedGage.settings
            return current
        }
        if case .search(let location) = viewContext {
            return vm.previews[location.id] ?? location
        }
        return nil
    }

    private var isFavorite: Bool {
        savedLocation != nil
    }

    private var boundLocation: Binding<Location?> {
        let id = locationId
        return Binding<Location?>(get: {
            SharedViewModel.shared.currentProfile?.gauges.first(where: { $0.id == id }) ?? location
        }, set: { new in
            if let new, let index = SharedViewModel.shared.currentProfile?.gauges.firstIndex(where: { $0.id == id }) {
                SharedViewModel.shared.currentProfile?.gauges[index] = new
            }
        })
    }

    private var layoutBinding: Binding<PageLayout> {
        let location = boundLocation
        return Binding<PageLayout>(get: {
            location.wrappedValue?.settings.dashboardSettings.effectiveLayout ?? .standard
        }, set: { newLayout in
            location.wrappedValue = location.wrappedValue?.withUpdatedSettings { settings in
                settings.dashboardSettings.layout = newLayout
                settings.dashboardSettings.displaySections = []
            }
        })
    }

    var body: some View {
        if let location {
            content(for: location)
        } else {
            ContentUnavailableView("Gage not found", systemImage: "water.waves")
        }
    }

    private func content(for location: Location) -> some View {
        let statistics = location.statistics

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    GageHeaderView(location: location,
                                   pull: mapPull,
                                   transitionNamespace: mapTransition) {
                        showingMap = true
                    }

                    PageLayoutView(location: location,
                                   statistics: statistics,
                                   layout: layoutBinding,
                                   canEdit: isFavorite,
                                   isEditing: $isEditingLayout,
                                   editItem: { item in
                                       // The overview's only setting is its forecast.
                                       if item.kind != .overview || location.hasForecast {
                                           editingItem = item
                                       }
                                   },
                                   editSection: { section in
                                       editingSection = section
                                   })
                    .padding(.horizontal, GageTheme.horizontalPadding)
                    .padding(.top, 16)
                    .padding(.bottom, 48)
                }
            }
            .ignoresSafeArea(edges: .top)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
            } action: { _, newValue in
                mapPull.update(newValue)
            }
            .onScrollPhaseChange { oldPhase, newPhase in
                if oldPhase == .interacting, newPhase != .interacting, mapPull.isArmed {
                    showingMap = true
                }
            }
            .sensoryFeedback(trigger: mapPull.isArmed) { _, armed in
                armed ? .impact(weight: .medium) : nil
            }
            .fullScreenCover(isPresented: $showingMap) {
                GageMapView(location: location)
                    .navigationTransition(.zoom(sourceID: "gage-map", in: mapTransition))
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isEditingLayout {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            AddSectionMenuContent(location: location) { section in
                                withAnimation(.snappy) {
                                    layoutBinding.wrappedValue.appendSection(section)
                                }
                                if let firstID = section.rows.first?.items.first?.id {
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(300))
                                        withAnimation {
                                            proxy.scrollTo(firstID, anchor: .center)
                                        }
                                    }
                                }
                            }
                            Divider()
                            Button("Reset layout", systemImage: "arrow.counterclockwise", role: .destructive) {
                                confirmingReset = true
                            }
                        } label: {
                            Label("Add section", systemImage: "plus")
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            withAnimation(.snappy) {
                                isEditingLayout = false
                            }
                        }
                    }
                } else {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if isFavorite {
                            Menu {
                                Button {
                                    editingWidget = true
                                } label: {
                                    Label("Edit widget", systemImage: "widget.small")
                                }
                                Button {
                                    renaming = true
                                } label: {
                                    Label("Rename gage", systemImage: "pencil")
                                }
                                Button {
                                    withAnimation(.snappy) {
                                        isEditingLayout = true
                                    }
                                } label: {
                                    Label("Edit page", systemImage: "square.grid.2x2")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    withAnimation {
                                        removedGage = location
                                        vm.removeFavoriteLocation(location.id)
                                        vm.loadGage(location)
                                    }
                                } label: {
                                    Label("Remove from My Gages", systemImage: "star.slash")
                                }
                            } label: {
                                Label("More", systemImage: "ellipsis")
                            }
                        } else {
                            Button {
                                withAnimation {
                                    vm.addFavoriteLocation(location)
                                }
                            } label: {
                                Label("Add to My Gages", systemImage: "star")
                            }
                        }
                    }
                }
            }
            .navigationBarBackButtonHidden(isEditingLayout)
            .sensoryFeedback(.success, trigger: isFavorite)
            .sensoryFeedback(trigger: isEditingLayout) { _, editing in
                editing ? .impact(weight: .medium) : nil
            }
            .onChange(of: isFavorite) {
                if isFavorite {
                    removedGage = nil
                } else {
                    isEditingLayout = false
                }
            }
            .sheet(item: $editingSection) { section in
                EditSectionSheet(section: section, location: location) { title, metricCode in
                    withAnimation(.snappy) {
                        let previous = section.metricCode.flatMap { code in location.metrics.first(where: { $0.descriptor.code == code })?.kind }
                        let next = metricCode.flatMap { code in location.metrics.first(where: { $0.descriptor.code == code })?.kind }
                        layoutBinding.wrappedValue.setReading(metricCode, forSection: section.id)
                        layoutBinding.wrappedValue.updateSection(section.id) { updated in
                            updated.title = title
                            if let next, metricCode != section.metricCode {
                                updated.icon = next.symbol
                                if title == previous?.displayName {
                                    updated.title = next.displayName
                                }
                            }
                        }
                    }
                } remove: {
                    withAnimation(.snappy) {
                        layoutBinding.wrappedValue.removeSection(section.id)
                    }
                }
            }
            .sheet(item: $editingItem) { item in
                EditBlockSheet(item: item, location: location, statistics: statistics) { updated in
                    withAnimation(.snappy) {
                        layoutBinding.wrappedValue.update(updated.id) { $0 = updated }
                    }
                }
            }
            .confirmationDialog("Reset this page to the default layout?", isPresented: $confirmingReset, titleVisibility: .visible) {
                Button("Reset layout", role: .destructive) {
                    withAnimation(.snappy) {
                        boundLocation.wrappedValue = boundLocation.wrappedValue?.withUpdatedSettings { settings in
                            settings.dashboardSettings.layout = nil
                            settings.dashboardSettings.displaySections = []
                        }
                    }
                }
            }
            .sheet(isPresented: $editingWidget) {
                WidgetEditorSheet(location: boundLocation)
            }
            .sheet(isPresented: $renaming) {
                RenameGageSheet(location: boundLocation)
            }
            .task(id: location.id) {
                if isFavorite {
                    vm.loadStatisticsIfNeeded(for: location.id)
                } else {
                    vm.loadGage(location)
                }
            }
        }
    }
}

struct WidgetEditorSheet: View {
    @Binding var location: Location?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            if let location {
                VStack {
                    TabView {
                        VStack {
                            MediumWidgetView(data: location)
                                .padding()
                                .background {
                                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                                        .fill(LinearGradient(colors: [location.settings.widgetSettings.topColor.toSwiftUIColor, location.settings.widgetSettings.bottomColor.toSwiftUIColor], startPoint: .top, endPoint: .bottom))
                                }
                                .frame(height: 150)
                                .shadow(radius: 8)
                            Spacer()
                        }

                        VStack {
                            SmallWidgetView(data: location)
                                .padding()
                                .background {
                                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                                        .fill(LinearGradient(colors: [location.settings.widgetSettings.topColor.toSwiftUIColor, location.settings.widgetSettings.bottomColor.toSwiftUIColor], startPoint: .top, endPoint: .bottom))
                                }
                                .frame(width: 150, height: 150)
                                .shadow(radius: 8)
                            Spacer()
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .always))
                    .indexViewStyle(.page(backgroundDisplayMode: .always))
                    .frame(height: 175)

                    ScrollView {
                        WidgetSettingsView(location: $location)
                    }
                }
                .padding()
                .navigationTitle("Edit widget")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
    }
}

@MainActor
private func seedPreview(favorite: Bool, statistics: DailyStatistics) -> Location {
    var location = Location.sampleData
    location.statistics = statistics
    location.fetchedAt = .now
    SharedViewModel.shared.currentProfile = favorite ? Profile(gauges: [location], markers: []) : .empty
    return location
}

#Preview("Favorite, with normal ranges") {
    let location = seedPreview(favorite: true, statistics: .sample)
    NavigationStack {
        StreamConditionsFullscreenView(context: .favorite(id: location.id))
    }
}

#Preview("Favorite, with forecast") {
    let location = Location.sampleWithForecast
    let _ = SharedViewModel.shared.currentProfile = Profile(gauges: [location], markers: [])
    NavigationStack {
        StreamConditionsFullscreenView(context: .favorite(id: location.id))
    }
}

#Preview("Search, no statistics") {
    let location = seedPreview(favorite: false, statistics: .empty)
    NavigationStack {
        StreamConditionsFullscreenView(context: .search(location: location))
    }
}
