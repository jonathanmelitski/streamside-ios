//
//  RootView.swift
//  USGS
//

import SwiftUI
import USGSShared

/// One map, with everything else in a sheet over it, or in a side panel where there's room.
struct RootView: View {
    @ObservedObject private var vm = SharedViewModel.shared
    @State private var router = AppRouter()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass

    private static let panelWidth: CGFloat = 380

    private var usesPanel: Bool {
        sizeClass == .regular
    }

    var body: some View {
        GeometryReader { geometry in
            // Selecting anything raises the sheet to its middle stop, so the map keeps that much clear at all times.
            // Following the sheet instead would shift the map under the person's finger.
            HomeMapView(bottomInset: usesPanel ? 0 : geometry.size.height * SheetStop.middleFraction,
                        leadingInset: usesPanel ? Self.panelWidth + 16 : 0)
        }
        // Typing in the sheet shouldn't shift the map behind it.
        .ignoresSafeArea(.keyboard)
        .overlay(alignment: .leading) {
            if usesPanel {
                SheetContent(isPanel: true)
                    .frame(width: Self.panelWidth)
                    .background(Color(uiColor: .systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                    .padding([.leading, .vertical], 16)
            }
        }
        .sheet(isPresented: .constant(!usesPanel)) {
            SheetContent(isPanel: false)
                .sheetOverMap(stop: $router.sheet)
                .environment(router)
        }
        .environment(router)
        .onAppear {
            router.launch()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else {
                vm.saveProfile()
                return
            }
            // Keeps gages current for as long as the app is open. Only out-of-date ones are loaded.
            while !Task.isCancelled {
                await vm.refreshData()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .onOpenURL { url in
            guard url.scheme == "usgswidget", url.host() == "open-conditions",
                  let id = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems?.first(where: { $0.name == "id" })?.value else { return }
            router.openLink(toGage: id)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: router.selections)
        .sensoryFeedback(.success, trigger: router.saves)
    }
}

/// My Gages and search, and the sheet that slides over them with whatever they open. Pages stay in place under whatever covers
/// them, so closing one returns to the same scroll position.
struct SheetContent: View {
    let isPanel: Bool

    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router

        home
            .sheet(isPresented: Binding(get: { router.isDetailOpen && !isPanel }, set: { if !$0 { router.closeDetail() } })) {
                DetailPages()
                    .modalsOverSheet(isOnTop: router.isDetailOpen)
                    .sheetOverMap(stop: $router.detailSheet)
                    .environment(router)
            }
            .overlay {
                // A sheet would cover the middle of a wide screen, so there it slides over the panel instead.
                if isPanel, router.isDetailOpen {
                    DetailPages()
                        .background(Color(uiColor: .systemBackground))
                        .transition(.move(edge: .bottom))
                }
            }
            .animation(.smooth(duration: 0.35), value: router.isDetailOpen)
            // In the panel, details are part of the same view, so it can always present.
            .modalsOverSheet(isOnTop: isPanel || !router.isDetailOpen)
    }

    private var home: some View {
        ZStack(alignment: .top) {
            HomeSheet()
                .shown(router.route == .home)
            if router.route == .search {
                GageSearchResults()
                    .transition(.opacity)
            }
        }
        .sheetPage { router.raise() }
    }
}

/// What's open in the sheet over the main one.
private struct DetailPages: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(router.details, id: \.self) { detail in
                page(for: detail)
                    .shown(detail == router.details.last)
                    .transition(.opacity)
            }
        }
        .sheetPage { router.raiseDetail() }
    }

    @ViewBuilder
    private func page(for detail: Detail) -> some View {
        switch detail {
        case .gage(let id): GageSheet(id: id)
        case .parking(let spot): ParkingSheet(spot: spot)
        }
    }
}

private extension View {
    func modalsOverSheet(isOnTop: Bool) -> some View {
        modifier(ModalsOverSheet(isOnTop: isOnTop))
    }
}

/// Everything that opens over a sheet: reports, editors and questions. A sheet can't present while another one covers it, so
/// both have this and only the one on top uses it.
private struct ModalsOverSheet: ViewModifier {
    let isOnTop: Bool

    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(AppRouter.self) private var router
    @Namespace private var reports

    func body(content: Content) -> some View {
        content
            .environment(\.reportNamespace, reports)
            .fullScreenCover(item: whileOnTop(\.report)) { report in
                // Grows out of its card. Dragging down shrinks it back in.
                page(for: report)
                    .navigationTransition(.zoom(sourceID: report, in: reports))
                    .environment(router)
            }
            .alert("Remove \(router.removing.flatMap { vm.savedGage($0)?.displayTitle } ?? "this gage")?",
                   isPresented: Binding(get: { isOnTop && router.removing != nil }, set: { if !$0, isOnTop { router.removing = nil } }),
                   presenting: router.removing) { id in
                Button("Remove", role: .destructive) {
                    router.confirmRemoval(of: id)
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The changes you made to its name and widget will be deleted too.")
            }
            .sheet(item: whileOnTop(\.modal)) { modal in
                switch modal {
                case .widgetEditor(let id):
                    WidgetEditor(location: vm.binding(forGage: id))
                case .rename(let id):
                    RenameGageSheet(location: vm.binding(forGage: id))
                }
            }
    }

    private func whileOnTop<Item>(_ item: ReferenceWritableKeyPath<AppRouter, Item?>) -> Binding<Item?> {
        Binding(get: { isOnTop ? router[keyPath: item] : nil }, set: { if isOnTop { router[keyPath: item] = $0 } })
    }

    @ViewBuilder
    private func page(for report: Report) -> some View {
        switch report {
        case .reportCard(let id):
            if let location = vm.gage(id), let lead = location.reportCardStatus, let comparison = lead.comparison {
                RiverReportCardView(location: location, lead: lead, comparison: comparison)
            } else {
                missingReport
            }
        case .forecast(let id):
            if let location = vm.gage(id), let status = location.forecastStatus, let outlook = status.outlook {
                ForecastReportView(location: location, status: status, outlook: outlook)
            } else {
                missingReport
            }
        }
    }

    /// A refresh can take away what a report was based on while it's open.
    private var missingReport: some View {
        VStack(alignment: .trailing) {
            CloseButton { router.report = nil }
            ContentUnavailableView("No longer available", systemImage: "water.waves")
        }
        .padding(GageTheme.horizontalPadding)
    }
}

extension EnvironmentValues {
    /// Connects a report's card to its page, so one can grow out of the other.
    @Entry var reportNamespace: Namespace.ID?
}

extension View {
    /// Hides a page without removing it, so it keeps its scroll position.
    func shown(_ isShown: Bool) -> some View {
        self
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}

#Preview {
    let _ = SharedViewModel.shared.currentProfile = Profile(gauges: [.sampleWithForecast], markers: [])
    RootView()
}

#Preview("Nothing saved") {
    let _ = SharedViewModel.shared.currentProfile = .empty
    RootView()
}
