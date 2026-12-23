//
//  WidgetSettingsView.swift
//  USGS
//
//  Created by Jonathan Melitski on 9/11/25.
//

import SwiftUI
import USGSShared

struct WidgetSettingsView: View {
    @Binding var location: Location?
    @State var editingLabelOverride: WidgetDisplaySeries? = nil
    
    private enum GraphContent: CaseIterable {
        case off, observed, withForecast
        
        // Segments share the width equally, so "Observed + Forecast" would be cut off on a phone.
        var title: String {
            switch self {
            case .off: "Off"
            case .observed: "Observed"
            case .withForecast: "With Forecast"
            }
        }
    }
    
    private func graphContent(for metric: LocationDataMetric, in location: Location) -> Binding<GraphContent> {
        let code = metric.descriptor.code
        return Binding(get: {
            guard let series = location.settings.graphSettings.series.first(where: { $0.usgsGraphedElement.code == code }) else { return .off }
            return series.showsForecast ?? true ? .withForecast : .observed
        }, set: { new in
            withAnimation {
                self.location = location.withUpdatedSettings { settings in
                    guard new != .off else {
                        settings.graphSettings.series.removeAll { $0.usgsGraphedElement.code == code }
                        return
                    }
                    if !settings.graphSettings.series.contains(where: { $0.usgsGraphedElement.code == code }) {
                        settings.graphSettings.series.append(.init(usgsGraphedElement: metric.descriptor))
                    }
                    for index in settings.graphSettings.series.indices where settings.graphSettings.series[index].usgsGraphedElement.code == code {
                        settings.graphSettings.series[index].showsForecast = new == .withForecast
                    }
                }
            }
        })
    }
    
    var body: some View {
        if let location {
            VStack(alignment: .leading) {
                
                let titleOverrideText = Binding<String>(get: {
                    return location.settings.widgetSettings.titleOverride ?? ""
                }, set: { new in
                    withAnimation {
                        self.location = location.withUpdatedSettings { settings in
                            settings.widgetSettings.titleOverride = new != "" ? new : nil
                        }
                    }
                })
                
                Text("Widget Settings")
                    .font(.title2)
                    .bold()
                Divider()
                HStack {
                    Text("Title Override")
                    Spacer()
                    TextField("Title Override", text: titleOverrideText, prompt: Text(location.displayTitle))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .truncationMode(.middle)
                        .frame(maxWidth: 250)
                }
                
                let topColor = Binding<Color>(get: {
                    location.settings.widgetSettings.topColor.toSwiftUIColor
                }, set: { new in
                    withAnimation {
                        self.location = location.withUpdatedSettings { settings in
                            settings.widgetSettings.topColor = CodableColor(from: new)
                        }
                    }
                })
                let bottomColor = Binding<Color>(get: {
                    location.settings.widgetSettings.bottomColor.toSwiftUIColor
                }, set: { new in
                    withAnimation {
                        self.location = location.withUpdatedSettings { settings in
                            settings.widgetSettings.bottomColor = CodableColor(from: new)
                        }
                    }
                })
                
                HStack {
                    Text("Top Gradient Color")
                    Spacer()
                    ColorPicker("", selection: topColor)
                }
                
                HStack {
                    Text("Bottom Gradient Color")
                    Spacer()
                    ColorPicker("", selection: bottomColor)
                }
                Divider()
                
                Text("Graph Settings")
                    .font(.title2)
                    .bold()
                Divider()
                
                let graphDays = Binding<Int>(get: {
                    location.settings.graphSettings.domainDays
                }, set: { new in
                    withAnimation {
                        self.location = location.withUpdatedSettings { settings in
                            settings.graphSettings.domainDays = new
                        }
                    }
                })
                HStack {
                    Text("Graph Domain (days)")
                    Spacer()
                    Stepper("", value: graphDays, in: 1...7)
                    Text(String(location.settings.graphSettings.domainDays))
                        .contentTransition(.numericText())
                        .padding(4)
                        .padding(.horizontal)
                        .bold()
                        .background(RoundedRectangle(cornerRadius: 4).stroke(lineWidth: 0.25))
            
                }
                ForEach(location.metrics, id: \.descriptor.code) { metric in
                    let enabled = Binding(get: {
                        location.settings.graphSettings.series.contains { series in
                            series.usgsGraphedElement.code == metric.descriptor.code
                        }
                    }, set: { new in
                        if new {
                            withAnimation {
                                self.location = location.withUpdatedSettings { settings in
                                    settings.graphSettings.series.append(.init(usgsGraphedElement: metric.descriptor))
                                }
                            }
                        } else {
                            withAnimation {
                                self.location = location.withUpdatedSettings { settings in
                                    settings.graphSettings.series.removeAll { el in
                                        el.usgsGraphedElement.code == metric.descriptor.code
                                    }
                                }
                            }
                        }
                    })
                    
                    let color = Binding<Color>(get: {
                        guard let series = location.settings.graphSettings.series.first(where: { series in
                            series.usgsGraphedElement.code == metric.descriptor.code
                        }) else { return Color.blue }
                        
                        return series.graphForegroundColor.toSwiftUIColor
                    }, set: { new in
                        guard let series = location.settings.graphSettings.series.first(where: { series in
                            series.usgsGraphedElement.code == metric.descriptor.code
                        }) else { return }
                        
                        withAnimation {
                            self.location = location.withUpdatedSettings { settings in
                                let seriesIndex = settings.graphSettings.series.firstIndex(where: { $0.usgsGraphedElement.code == series.usgsGraphedElement.code })!
                                settings.graphSettings.series[seriesIndex].graphForegroundColor = CodableColor(from: new)
                            }
                        }
                    })
                    
                    let hasForecast = location.hasForecast(forCode: metric.descriptor.code)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(metric.kind.displayName)
                            Spacer()
                            if enabled.wrappedValue {
                                ColorPicker("", selection: color)
                                    .labelsHidden()
                            }
                            if !hasForecast {
                                Toggle(isOn: enabled, label: {})
                                    .labelsHidden()
                            }
                        }
                        .frame(minHeight: 32)
                        
                        if hasForecast {
                            Picker(metric.kind.displayName, selection: graphContent(for: metric, in: location)) {
                                ForEach(GraphContent.allCases, id: \.self) { content in
                                    Text(content.title).tag(content)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }
                    .padding(.vertical, 4)
                }
                
                Divider()
                
                Text("Value Settings")
                    .font(.title2)
                    .bold()
                Divider()
                ForEach(location.metrics, id: \.descriptor.code) { metric in
                    let enabled = Binding(get: {
                        return location.settings.displaySettings.series.contains {
                            $0.metric.code == metric.descriptor.code
                        }
                    }, set: { new in
                        if new {
                            withAnimation {
                                self.location = location.withUpdatedSettings { settings in
                                    settings.displaySettings.series.append(.init(metric: metric.descriptor))
                                }
                            }
                        } else {
                            withAnimation {
                                self.location = location.withUpdatedSettings { settings in
                                    settings.displaySettings.series.removeAll {
                                        $0.metric.code == metric.descriptor.code
                                    }
                                }
                            }
                        }
                    })
                    
                    let editingOverride = Binding<Bool>(get: {
                        guard let editing = self.editingLabelOverride else { return false }
                        return editing.metric.code == metric.descriptor.code
                    }, set: { new in
                        guard let metric = location.settings.displaySettings.series.first(where: { $0.metric.code == metric.descriptor.code }), new else {
                            self.editingLabelOverride = nil
                            return
                        }
                        
                        self.editingLabelOverride = metric
                    })
                    
                    let editOverrideText = Binding<String>(get: {
                        guard let series = location.settings.displaySettings.series.first(where: { $0.metric.code == metric.descriptor.code }) else { return metric.descriptorSpecificLabelShort }
                        
                        return series.labelOverride ?? metric.descriptorSpecificLabelShort
                    }, set: { new in
                        withAnimation {
                            self.location = location.withUpdatedSettings { settings in
                                guard let seriesIdx = settings.displaySettings.series.firstIndex(where: { $0.metric.code == metric.descriptor.code }) else { return }
                                settings.displaySettings.series[seriesIdx].labelOverride = new
                            }
                        }
                    })
                    
                    HStack {
                        Text(metric.kind.displayName)
                        if enabled.wrappedValue {
                            Spacer()
                            Button("Edit Label") {
                                editingOverride.wrappedValue.toggle()
                            }
                            .popover(isPresented: editingOverride) {
                                TextField(text: editOverrideText, prompt: Text("Label"), label: { Text("Label") })
                                    .padding()
                                    .presentationCompactAdaptation(.popover)
                            }
                        }
                        Toggle(isOn: enabled, label: {})
                    }
                    .padding(.vertical, 4)
                }
            }
            .shadow(radius: 0)
        }
    }
}

#Preview("With forecast") {
    @Previewable @State var location: Location? = .sampleWithForecast
    ScrollView {
        WidgetSettingsView(location: $location)
            .padding()
    }
}
