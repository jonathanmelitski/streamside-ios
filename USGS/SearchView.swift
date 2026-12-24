//
//  SearchView.swift
//  USGS
//
//  Created by Jonathan Melitski on 5/27/25.
//

import SwiftUI
import USGSShared
import MapKit
import DotLottie

struct SearchView: View {
    @EnvironmentObject var vm: SharedViewModel
    @State var locationsToShow: [BasicLocation] = []
    @State var selectedLocation: BasicLocation? = nil
    @State var showTextSearchSheet: Bool = false
    @State var mapCameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
    
    private var selectedLocationData: Location? {
        guard let id = selectedLocation?.id else { return nil }
        return vm.currentProfile?.gauges.first(where: { $0.id == id }) ?? vm.previews[id]
    }
    
    var body: some View {
        ZStack {
            Map(position: $mapCameraPosition, selection: $selectedLocation) {
                ForEach(locationsToShow) { loc in
                    Marker(coordinate: CLLocationCoordinate2D(latitude: loc.geo.latitude, longitude: loc.geo.longitude), label: { Text(loc.name.uppercased()) })
                        .tag(loc)
                }
            }
            .mapControls {
                MapUserLocationButton()
            }
            .onMapCameraChange(frequency: .continuous) { ctx in
                guard ctx.camera.distance < 200000 else { return }
                filter(ctx)
            }
            .onMapCameraChange(frequency: .onEnd) { ctx in
                guard ctx.camera.distance > 200000 else { return }
                guard ctx.camera.distance < 1000000 else {
                    withAnimation {
                        self.locationsToShow = []
                    }
                    return
                }
                filter(ctx)
            }
            VStack {
                Spacer()
                if let selectedLocationData {
                    NavigationLink(value: selectedLocationData) {
                        MediumWidgetView(data: selectedLocationData)
                            .overlay {
                                if selectedLocationData.metrics.isEmpty {
                                    GageLoadStatus(state: vm.loadStates[selectedLocationData.id]) {
                                        vm.loadGage(selectedLocationData)
                                    }
                                    .foregroundStyle(.white)
                                    .tint(.white)
                                }
                            }
                            .frame(height: 150)
                            .background {
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(LinearGradient(colors: [Color("TopGradient"), Color("BottomGradient")], startPoint: .top, endPoint: .bottom))
                            }
                            .overlay {
                                HStack {
                                    Spacer()
                                    VStack {
                                        let isFavorite = (vm.currentProfile?.gauges ?? []).contains(where: { $0.id == selectedLocation?.id })
                                        Button {
                                            if isFavorite {
                                                vm.removeFavoriteLocation(selectedLocation!.id)
                                            } else {
                                                vm.addFavoriteLocation(selectedLocationData)
                                            }
                                        } label: {
                                            Image(systemName: isFavorite ? "star.fill" : "star")
                                                .foregroundStyle(.yellow)
                                                .font(.title)
                                        }
                                        .padding()
                                        
                                        Spacer()
                                    }
                                }
                            }
                            .padding()
                            .shadow(radius: 8)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: selectedLocation)
        .onChange(of: selectedLocation) {
            self.showTextSearchSheet = false
            guard let loc = selectedLocation else { return }
            vm.loadGage(Location(loc))
            withAnimation(.easeOut(duration: 0.2)) {
                self.mapCameraPosition = .camera(.init(centerCoordinate: .init(latitude: loc.geo.latitude, longitude: loc.geo.longitude), distance: 10000))
            }
            
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    withAnimation {
                        self.showTextSearchSheet = true
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                }
            }
        }
        .sheet(isPresented: $showTextSearchSheet) {
            LocationSearchSheetView(selectedLocation: $selectedLocation)
                .padding()
        }
        .navigationTitle("Add New Gage")
        .navigationBarTitleDisplayMode(.inline)
    }
    
    func filter(_ ctx: MapCameraUpdateContext) {
        let minLat = ctx.region.center.latitude - ctx.region.span.latitudeDelta / 2
        let maxLat = ctx.region.center.latitude + ctx.region.span.latitudeDelta / 2
        let minLong = ctx.region.center.longitude - ctx.region.span.longitudeDelta / 2
        let maxLong = ctx.region.center.longitude + ctx.region.span.longitudeDelta / 2
        
        withAnimation {
            self.locationsToShow = vm.allLocations.filter { el in
                let lat = el.geo.latitude
                let long = el.geo.longitude
                
                return lat >= minLat && lat <= maxLat && long >= minLong && long <= maxLong
            }
        }
    }
}

struct LocationSearchSheetView: View {
    @Binding var selectedLocation: BasicLocation?
    @ObservedObject var vm = SharedViewModel.shared
    
    @State var query: String = ""
    
    var body: some View {
        VStack {
            TextField("Search", text: $query, prompt: Text("Search Locations").font(.title2))
            Divider()
            List(vm.allLocations.sorted(by: {
                if $0.state == $1.state {
                    return $0.name < $1.name
                } else {
                    return $0.state < $1.state
                }
            }).filter({ query != "" ? $0.name.lowercased().contains(query.lowercased()) : true }), id: \.self) { location in
                Button(action: {
                    self.selectedLocation = location
                }) {
                    Text(location.name)
                }
                .buttonStyle(.plain)
                .textCase(.uppercase)
            }
            .listStyle(.plain)
        }
    }
}

#Preview {
    NavigationStack {
        SearchView()
            .environmentObject(SharedViewModel.shared)
    }
}
