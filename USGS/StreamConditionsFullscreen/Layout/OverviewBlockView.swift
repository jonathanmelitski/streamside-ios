//
//  OverviewBlockView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

struct OverviewBlockView: View {
    let location: Location
    let statistics: DailyStatistics?
    var showsForecast = true
    
    @ObservedObject var vm = SharedViewModel.shared
    
    @State private var selectedCode: String?
    
    var body: some View {
        let statuses = location.metrics
            .compactMap { location.status(forCode: $0.descriptor.code, statistics: statistics, includesForecast: showsForecast) }
            .filter { $0.latest != nil }
            .sorted(by: { $0.kind.heroPriority < $1.kind.heroPriority })
        let selected = statuses.first(where: { $0.kind.code == selectedCode }) ?? statuses.first
        
        VStack(alignment: .leading, spacing: 20) {
            if let selected {
                GageHeroView(status: selected)
                GageOverviewGraph(status: selected)
                    .id(selected.kind.code)
                    .transition(.opacity)
            } else {
                GageLoadStatus(state: vm.loadStates[location.id]) {
                    vm.loadGage(location)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 240)
            }
            
            if statuses.count > 1 {
                VStack(spacing: 2) {
                    ForEach(statuses, id: \.kind.code) { status in
                        MetricRowView(status: status, isSelected: status.kind.code == selected?.kind.code) {
                            withAnimation(.snappy) {
                                selectedCode = status.kind.code
                            }
                        }
                    }
                }
                .padding(.horizontal, -12)
                .sensoryFeedback(.selection, trigger: selectedCode)
            }
        }
    }
}

#Preview("Forecast") {
    ScrollView {
        OverviewBlockView(location: .sampleWithForecast, statistics: .sample)
            .padding()
    }
}

#Preview("No forecast") {
    ScrollView {
        OverviewBlockView(location: .sampleData, statistics: .sample)
            .padding()
    }
}
