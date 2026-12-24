//
//  BlockSheets.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

extension Location {
    var reportingMetrics: [LocationDataMetric] {
        metrics
            .filter { $0.latestPoint != nil }
            .sorted(by: { $0.kind.heroPriority < $1.kind.heroPriority })
    }
}

struct AddBlockMenuContent: View {
    let location: Location
    let sectionReading: String?
    var allowsFullWidth = true
    let add: (LayoutItem) -> Void

    private static let readingKinds: [LayoutItem.Kind] = [.reading, .graph, .value]

    private var sectionMetric: LocationDataMetric? {
        location.reportingMetrics.first(where: { $0.descriptor.code == sectionReading })
    }

    var body: some View {
        if let sectionMetric {
            Section(sectionMetric.kind.displayName) {
                ForEach(Self.readingKinds, id: \.self) { kind in
                    Button(kind.title, systemImage: kind.symbol) {
                        add(LayoutItem(kind: kind, metricCode: sectionMetric.descriptor.code))
                    }
                }
            }
            Menu("Other reading", systemImage: "square.stack.3d.up") {
                kindMenus(excluding: sectionMetric.descriptor.code)
            }
        } else {
            kindMenus(excluding: nil)
        }
        if allowsFullWidth {
            Divider()
            Button(LayoutItem.Kind.overview.title, systemImage: LayoutItem.Kind.overview.symbol) {
                add(LayoutItem(kind: .overview))
            }
        }
    }

    private func kindMenus(excluding code: String?) -> some View {
        ForEach(Self.readingKinds, id: \.self) { kind in
            Menu(kind.title, systemImage: kind.symbol) {
                ForEach(location.reportingMetrics.filter { $0.descriptor.code != code }, id: \.descriptor.code) { metric in
                    Button(metric.kind.displayName, systemImage: metric.kind.symbol) {
                        add(LayoutItem(kind: kind, metricCode: metric.descriptor.code))
                    }
                }
            }
        }
    }
}

struct AddSectionMenuContent: View {
    let location: Location
    let add: (LayoutSection) -> Void

    var body: some View {
        Section("New section") {
            ForEach(location.reportingMetrics, id: \.descriptor.code) { metric in
                Button(metric.kind.displayName, systemImage: metric.kind.symbol) {
                    add(.standard(metricCode: metric.descriptor.code, title: metric.kind.displayName, icon: metric.kind.symbol))
                }
            }
        }
        Button("Empty section", systemImage: "square.dashed") {
            add(LayoutSection(title: "New section", icon: "square.grid.2x2"))
        }
    }
}

struct EditBlockSheet: View {
    let location: Location
    let statistics: DailyStatistics?
    let save: (LayoutItem) -> Void

    @State private var item: LayoutItem
    @Environment(\.dismiss) private var dismiss

    init(item: LayoutItem, location: Location, statistics: DailyStatistics?, save: @escaping (LayoutItem) -> Void) {
        self.location = location
        self.statistics = statistics
        self.save = save
        self._item = State(initialValue: item)
    }

    private var graphOptions: Binding<GraphOptions> {
        Binding(get: { item.graph ?? GraphOptions() }, set: { item.graph = $0 })
    }

    private var showsForecast: Binding<Bool> {
        Binding(get: { item.showsForecast ?? true }, set: { item.showsForecast = $0 })
    }

    private var hasForecast: Bool {
        item.kind == .overview ? location.hasForecast : location.hasForecast(forCode: item.metricCode)
    }

    private var statisticChoices: [DashboardValueStatistic] {
        DashboardValueStatistic.allCases.filter { $0 != .forecastHigh || hasForecast || item.statistic == .forecastHigh }
    }

    private var lineColor: Binding<Color> {
        Binding(get: { graphOptions.wrappedValue.color?.toSwiftUIColor ?? .accentColor },
                set: { graphOptions.wrappedValue.color = CodableColor(from: $0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                if item.kind == .graph, let status = location.status(forCode: item.metricCode, statistics: statistics, includesForecast: showsForecast.wrappedValue), status.latest != nil {
                    Section {
                        GageOverviewGraph(status: status, options: graphOptions.wrappedValue)
                            .allowsHitTesting(false)
                            .animation(.snappy, value: graphOptions.wrappedValue)
                            .animation(.snappy, value: showsForecast.wrappedValue)
                    }
                }
                if item.kind.usesReading {
                    Picker("Reading", selection: Binding(get: { item.metricCode ?? "" }, set: { item.metricCode = $0 })) {
                        ForEach(location.reportingMetrics, id: \.descriptor.code) { metric in
                            Label(metric.kind.displayName, systemImage: metric.kind.symbol)
                                .tag(metric.descriptor.code)
                        }
                    }
                }
                if item.kind == .value {
                    Picker("Show", selection: Binding(get: { item.statistic }, set: { item.statistic = $0 })) {
                        Text("Automatic").tag(DashboardValueStatistic?.none)
                        ForEach(statisticChoices, id: \.self) { statistic in
                            Text(statistic.title).tag(DashboardValueStatistic?.some(statistic))
                        }
                    }
                }
                if hasForecast, item.kind != .value {
                    Toggle("Forecast", isOn: showsForecast)
                }
                if item.kind == .graph {
                    Section {
                        Picker("Time range", selection: graphOptions.days) {
                            ForEach(GraphOptions.dayChoices, id: \.self) { days in
                                Text(days == 1 ? "1 day" : "\(days) days").tag(days)
                            }
                        }
                        Toggle("Normal range", isOn: graphOptions.showsNormalRange)
                        Toggle("Fill below line", isOn: graphOptions.fillsArea)
                        Toggle("Start at zero", isOn: graphOptions.startsAtZero)
                        ColorPicker("Line color", selection: lineColor, supportsOpacity: false)
                        if graphOptions.wrappedValue.color != nil {
                            Button("Use default color") {
                                graphOptions.wrappedValue.color = nil
                            }
                        }
                    }
                }
            }
            .navigationTitle(item.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(item)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents(item.kind == .graph ? [.large] : [.medium])
    }
}

struct EditSectionSheet: View {
    let location: Location
    let save: (_ title: String, _ metricCode: String?) -> Void
    let remove: () -> Void

    @State private var title: String
    @State private var metricCode: String?
    @State private var confirmingRemove = false
    @Environment(\.dismiss) private var dismiss

    init(section: LayoutSection, location: Location,
         save: @escaping (_ title: String, _ metricCode: String?) -> Void,
         remove: @escaping () -> Void) {
        self.location = location
        self.save = save
        self.remove = remove
        self._title = State(initialValue: section.title ?? "")
        self._metricCode = State(initialValue: section.metricCode)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title)
                Picker("Reading", selection: $metricCode) {
                    Text("None").tag(String?.none)
                    ForEach(location.reportingMetrics, id: \.descriptor.code) { metric in
                        Label(metric.kind.displayName, systemImage: metric.kind.symbol)
                            .tag(String?.some(metric.descriptor.code))
                    }
                }
                Section {
                    Button("Remove section", role: .destructive) {
                        confirmingRemove = true
                    }
                }
            }
            .navigationTitle("Section")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        save(trimmed.isEmpty ? "Section" : trimmed, metricCode)
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Remove this section and everything in it?", isPresented: $confirmingRemove, titleVisibility: .visible) {
                Button("Remove section", role: .destructive) {
                    remove()
                    dismiss()
                }
            }
        }
        .presentationDetents([.medium])
    }
}

#Preview("Edit graph") {
    EditBlockSheet(item: LayoutItem(kind: .graph, metricCode: "00060"), location: .sampleData, statistics: .sample) { _ in }
}

#Preview("Edit section") {
    EditSectionSheet(section: .standard(metricCode: "00010", title: "Water temperature", icon: "thermometer.medium"),
                     location: .sampleData) { _, _ in } remove: {}
}
