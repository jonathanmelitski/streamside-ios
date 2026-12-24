//
//  WidgetEditor.swift
//  USGS
//

import SwiftUI
import USGSShared

/// Edits a gage's widget. Changes save as they're made.
struct WidgetEditor: View {
    @Binding var location: Location?

    fileprivate enum Part: String, CaseIterable {
        case values = "Values"
        case graph = "Graph"
        case style = "Style"
    }

    @Environment(\.dismiss) private var dismiss
    @State private var part: Part = .values
    @State private var size: WidgetPreview.Size = .medium

    var body: some View {
        NavigationStack {
            if let location {
                VStack(spacing: 16) {
                    preview(for: location)

                    Picker("Edit", selection: $part) {
                        ForEach(Part.allCases, id: \.self) { part in
                            Text(part.rawValue).tag(part)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, GageTheme.horizontalPadding)

                    Form {
                        switch part {
                        case .values: ValuesSection(location: location, change: change)
                        case .graph: GraphSection(location: location, change: change)
                        case .style: StyleSection(location: location, change: change)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .contentMargins(.top, 0, for: .scrollContent)
                }
                .padding(.top, 8)
                .background(Color(uiColor: .systemGroupedBackground))
                .navigationTitle(location.displayTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Picker("Size", selection: $size.animation(.snappy)) {
                            ForEach(WidgetPreview.Size.allCases, id: \.self) { size in
                                Text(size.title).tag(size)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            } else {
                ContentUnavailableView("Gage not found", systemImage: "water.waves")
            }
        }
    }

    /// Tapping part of the widget goes to the settings for that part.
    private func preview(for location: Location) -> some View {
        WidgetPreview(location: location, size: size)
            .accessibilityHidden(true)
            .overlay {
                VStack(spacing: 0) {
                    jump(to: .style, label: "Edit title and background")
                        .frame(height: 40)
                    jump(to: .values, label: "Edit values")
                    jump(to: .graph, label: "Edit graph")
                        .frame(height: 50)
                }
            }
            .padding(.horizontal, GageTheme.horizontalPadding)
            .sensoryFeedback(.selection, trigger: part)
    }

    private func jump(to part: Part, label: String) -> some View {
        Button {
            self.part = part
        } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func change(_ modification: (inout LocationSettings) -> Void) {
        withAnimation {
            location = location?.withUpdatedSettings(modification)
        }
    }
}

private typealias SettingsChange = ((inout LocationSettings) -> Void) -> Void

// MARK: Values

private struct ValuesSection: View {
    let location: Location
    let change: SettingsChange

    var body: some View {
        Section {
            ForEach(location.metrics, id: \.descriptor.code) { metric in
                ValueRow(location: location, metric: metric, change: change)
            }
        }
    }
}

private struct ValueRow: View {
    let location: Location
    let metric: LocationDataMetric
    let change: SettingsChange

    private var code: String {
        metric.descriptor.code
    }

    private var series: WidgetDisplaySeries? {
        location.settings.displaySettings.series.first(where: { $0.metric.code == code })
    }

    private var isShown: Binding<Bool> {
        Binding(get: {
            series != nil
        }, set: { isOn in
            change { settings in
                settings.displaySettings.series.removeAll { $0.metric.code == code }
                if isOn {
                    settings.displaySettings.series.append(WidgetDisplaySeries(metric: metric.descriptor))
                }
            }
        })
    }

    /// Clearing the label goes back to the usual one.
    private var label: Binding<String> {
        Binding(get: {
            series?.labelOverride ?? ""
        }, set: { text in
            change { settings in
                if let index = settings.displaySettings.series.firstIndex(where: { $0.metric.code == code }) {
                    settings.displaySettings.series[index].labelOverride = text.isEmpty ? nil : text
                }
            }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(metric.kind.displayName, isOn: isShown)
            if series != nil {
                LabeledContent("Label") {
                    TextField("Label", text: label, prompt: Text(metric.descriptorSpecificLabelShort))
                        .multilineTextAlignment(.trailing)
                        .submitLabel(.done)
                }
                .foregroundStyle(.secondary)
                .frame(minHeight: 32)
            }
        }
    }
}

// MARK: Graph

private struct GraphSection: View {
    let location: Location
    let change: SettingsChange

    var body: some View {
        Section {
            Stepper(value: Binding(get: {
                location.settings.graphSettings.domainDays
            }, set: { days in
                change { $0.graphSettings.domainDays = days }
            }), in: 1...7) {
                LabeledContent("Days shown") {
                    Text(String(location.settings.graphSettings.domainDays))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
        }
        Section {
            ForEach(location.metrics, id: \.descriptor.code) { metric in
                GraphRow(location: location, metric: metric, change: change)
            }
        }
    }
}

private struct GraphRow: View {
    enum Content: String, CaseIterable {
        case off = "Off"
        case observed = "Observed"
        // Segments share the width equally, so "Observed + Forecast" would be cut off on a phone.
        case withForecast = "With Forecast"
    }

    let location: Location
    let metric: LocationDataMetric
    let change: SettingsChange

    private var code: String {
        metric.descriptor.code
    }

    private var series: WidgetGraphSeries? {
        location.settings.graphSettings.series.first(where: { $0.usgsGraphedElement.code == code })
    }

    private var isShown: Binding<Bool> {
        Binding(get: {
            series != nil
        }, set: { isOn in
            change { settings in
                settings.graphSettings.series.removeAll { $0.usgsGraphedElement.code == code }
                if isOn {
                    settings.graphSettings.series.append(WidgetGraphSeries(usgsGraphedElement: metric.descriptor))
                }
            }
        })
    }

    private var content: Binding<Content> {
        Binding(get: {
            guard let series else { return .off }
            return series.showsForecast ?? true ? .withForecast : .observed
        }, set: { new in
            change { settings in
                guard new != .off else {
                    settings.graphSettings.series.removeAll { $0.usgsGraphedElement.code == code }
                    return
                }
                if !settings.graphSettings.series.contains(where: { $0.usgsGraphedElement.code == code }) {
                    settings.graphSettings.series.append(WidgetGraphSeries(usgsGraphedElement: metric.descriptor))
                }
                for index in settings.graphSettings.series.indices where settings.graphSettings.series[index].usgsGraphedElement.code == code {
                    settings.graphSettings.series[index].showsForecast = new == .withForecast
                }
            }
        })
    }

    private var color: Binding<Color> {
        Binding(get: {
            series?.graphForegroundColor.toSwiftUIColor ?? .blue
        }, set: { new in
            change { settings in
                if let index = settings.graphSettings.series.firstIndex(where: { $0.usgsGraphedElement.code == code }) {
                    settings.graphSettings.series[index].graphForegroundColor = CodableColor(from: new)
                }
            }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if location.hasForecast(forCode: code) {
                Text(metric.kind.displayName)
                Picker(metric.kind.displayName, selection: content) {
                    ForEach(Content.allCases, id: \.self) { content in
                        Text(content.rawValue).tag(content)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } else {
                Toggle(metric.kind.displayName, isOn: isShown)
            }
            if series != nil {
                ColorPicker("Line color", selection: color, supportsOpacity: false)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Style

/// Ready-made backgrounds, all dark enough for the widget's white text.
private struct WidgetBackground: Identifiable {
    let name: String
    let top: CodableColor
    let bottom: CodableColor

    var id: String { name }

    private init(_ name: String, _ top: (CGFloat, CGFloat, CGFloat), _ bottom: (CGFloat, CGFloat, CGFloat)) {
        self.name = name
        self.top = CodableColor(red: top.0, green: top.1, blue: top.2, alpha: 1)
        self.bottom = CodableColor(red: bottom.0, green: bottom.1, blue: bottom.2, alpha: 1)
    }

    private init(standard name: String) {
        let settings = WidgetSettings.standard
        self.name = name
        self.top = settings.topColor
        self.bottom = settings.bottomColor
    }

    static let all: [WidgetBackground] = [
        WidgetBackground(standard: "Streamside"),
        WidgetBackground("Deep water", (0.04, 0.16, 0.33), (0.07, 0.36, 0.56)),
        WidgetBackground("Spruce", (0.05, 0.20, 0.17), (0.11, 0.39, 0.30)),
        WidgetBackground("Slate", (0.15, 0.18, 0.22), (0.31, 0.36, 0.42)),
        WidgetBackground("Brown trout", (0.24, 0.15, 0.08), (0.50, 0.33, 0.14)),
        WidgetBackground("Dusk", (0.14, 0.11, 0.31), (0.44, 0.25, 0.47)),
    ]
}

private struct StyleSection: View {
    let location: Location
    let change: SettingsChange

    private var title: Binding<String> {
        Binding(get: {
            location.settings.widgetSettings.titleOverride ?? ""
        }, set: { text in
            change { $0.widgetSettings.titleOverride = text.isEmpty ? nil : text }
        })
    }

    private func color(_ path: WritableKeyPath<WidgetSettings, CodableColor>) -> Binding<Color> {
        Binding(get: {
            location.settings.widgetSettings[keyPath: path].toSwiftUIColor
        }, set: { new in
            change { $0.widgetSettings[keyPath: path] = CodableColor(from: new) }
        })
    }

    var body: some View {
        Section("Background") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(WidgetBackground.all) { background in
                        swatch(background)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 16)
            }
            .listRowInsets(EdgeInsets())
            ColorPicker("Top color", selection: color(\.topColor), supportsOpacity: false)
            ColorPicker("Bottom color", selection: color(\.bottomColor), supportsOpacity: false)
        }
        Section("Title") {
            TextField("Title", text: title, prompt: Text(location.displayTitle))
                .submitLabel(.done)
        }
    }

    private func swatch(_ background: WidgetBackground) -> some View {
        let current = location.settings.widgetSettings
        let isSelected = current.topColor == background.top && current.bottomColor == background.bottom

        return Button {
            change { settings in
                settings.widgetSettings.topColor = background.top
                settings.widgetSettings.bottomColor = background.bottom
            }
        } label: {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [background.top.toSwiftUIColor, background.bottom.toSwiftUIColor], startPoint: .top, endPoint: .bottom))
                .frame(width: 52, height: 52)
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(background.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("With forecast") {
    @Previewable @State var location: Location? = .sampleWithForecast
    WidgetEditor(location: $location)
}
