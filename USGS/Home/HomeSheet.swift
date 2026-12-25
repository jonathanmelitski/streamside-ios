//
//  HomeSheet.swift
//  USGS
//

import SwiftUI
import USGSShared

struct HomeSheet: View {
    @ObservedObject private var vm = SharedViewModel.shared
    private let layers = MapLayerStore.shared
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
                        Button("Refresh gages", systemImage: "arrow.clockwise") {
                            Task { await vm.refreshData(force: true) }
                        }
                        if layers.isDownloaded {
                            Menu("Downloads", systemImage: "arrow.down.circle") {
                                Section("New York, \(layers.downloadSize.formatted(.byteCount(style: .file)))") {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        router.deleteLayers()
                                    }
                                }
                            }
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
