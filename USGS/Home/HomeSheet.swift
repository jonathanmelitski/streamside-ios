//
//  HomeSheet.swift
//  USGS
//

import SwiftUI
import USGSShared

struct HomeSheet: View {
    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(AppRouter.self) private var router
    @Environment(\.isSheetCompact) private var isCompact

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack {
                    Text("My Gages")
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Menu {
                        Button("Add a place", systemImage: "mappin") {
                            router.startPlacingPin()
                        }
                        Button("Refresh gages", systemImage: "arrow.clockwise") {
                            Task { await vm.refreshData(force: true) }
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly)
                            .font(.title3.weight(.semibold))
                            .frame(width: 44, height: 44)
                    }
                }

                Button {
                    router.startSearch()
                } label: {
                    Label("Search rivers and gages", systemImage: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, GageTheme.horizontalPadding)
            .padding(.top, 16)
            .padding(.bottom, 12)

            GagesList()
                .shown(!isCompact)
        }
    }
}

private struct GagesList: View {
    @ObservedObject private var vm = SharedViewModel.shared
    @Environment(AppRouter.self) private var router

    var body: some View {
        let gages = vm.currentProfile?.gauges ?? []
        let places = vm.currentProfile?.markers ?? []

        List {
            if gages.isEmpty {
                NoGagesView()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            ForEach(gages) { gage in
                Button {
                    router.openGage(gage)
                } label: {
                    GageRow(location: gage)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Rename gage", systemImage: "pencil") {
                        router.modal = .rename(gage.id)
                    }
                    Button("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") {
                        gage.openDirections()
                    }
                    Divider()
                    Button("Remove from My Gages", systemImage: "star.slash", role: .destructive) {
                        router.remove(gage.id)
                    }
                }
                .swipeActions {
                    // A destructive role would hide the row before the person has answered.
                    Button("Remove", systemImage: "star.slash") {
                        router.remove(gage.id)
                    }
                    .tint(.red)
                }
                .listRowBackground(Color.clear)
            }
            .onMove { source, destination in
                vm.currentProfile?.gauges.move(fromOffsets: source, toOffset: destination)
            }

            if !places.isEmpty {
                Section("Places") {
                    ForEach(places) { place in
                        Button {
                            router.openPlace(place.id)
                        } label: {
                            HStack(spacing: 12) {
                                PlaceIcon(place: place, size: 32)
                                Text(place.displayName)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                vm.deleteCoordinate(coordinate: place)
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

struct NoGagesView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ContentUnavailableView {
            Label("Find your river", systemImage: "water.waves")
        } actions: {
            Button("Find a gage") {
                router.startSearch()
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
