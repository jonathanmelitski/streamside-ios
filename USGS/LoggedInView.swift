//
//  LoggedInView.swift
//  USGS
//
//  Created by Jonathan Melitski on 9/28/25.
//

import SwiftUI
import USGSShared

struct LoggedInView: View {
    @ObservedObject var vm = SharedViewModel.shared
    @Environment(\.scenePhase) private var scenePhase
    
    var body: some View {
        TabView(selection: $vm.selectedTab) {
            Tab("Conditions", systemImage: "figure.fishing", value: .conditions) {
                NavigationStack(path: $vm.nav) {
                    StreamConditionsView()
                        .navigationDestination(for: Location.self) { loc in
                            let isFavorite = vm.currentProfile?.gauges.contains(where: { $0.id == loc.id }) ?? false
                            StreamConditionsFullscreenView(context: isFavorite ? .favorite(id: loc.id) : .search(location: loc))
                        }
                        .navigationDestination(for: String.self) { str in
                            switch str {
                            case "ADD NEW":
                                SearchView()
                            default:
                                exit(EXIT_FAILURE)
                            }
                        }
                }
            }
            Tab("My Map", systemImage: "map", value: .maps) {
                NavigationStack {
                    UserPersonalMapView()
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .environmentObject(vm)
        .environmentObject(LocationManager.shared)
        .onChange(of: vm.selectedTab) {
            self.vm.nav.removeLast(vm.nav.count)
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
            // Widget handling
            guard url.scheme == "usgswidget" else {
                return
            }
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
                print("Invalid URL")
                return
            }

            guard let action = components.host, action == "open-conditions" else {
                print("Unknown URL, we can't handle this one!")
                return
            }

            guard let locationId = components.queryItems?.first(where: { $0.name == "id" })?.value else {
                print("Location not found")
                return
            }
            
            vm.selectedTab = .conditions
            
            if let loc = vm.currentProfile?.gauges.first(where: { $0.id == locationId }) {
                Task { @MainActor in
                    vm.nav.removeLast(vm.nav.count)
                    try? await Task.sleep(nanoseconds: 250_000_000) // .25 seconds
                    vm.nav.append(loc)
                }
            }
        }
    }
}
