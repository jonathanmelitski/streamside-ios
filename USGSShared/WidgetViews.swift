//
//  WidgetViews.swift
//  USGS
//
//  Created by Jonathan Melitski on 5/27/25.
//

import SwiftUI
import Charts

private struct WidgetSeriesMarks: ChartContent {
    let data: Location

    var body: some ChartContent {
        let domain = Double(data.settings.graphSettings.domainDays) * 24 * 60 * 60
        ForEach(data.settings.graphSettings.series) { series in
            if let metric = data.metrics.first(where: { $0.descriptor == series.usgsGraphedElement }) {
                let points = metric.points
                let forecast = data.widgetForecast(for: metric).filter { $0.date <= Date.now.addingTimeInterval(domain) }
                // Starts at the latest reading so there is never a gap between the two lines.
                let forecastLine: [MetricPoint] = forecast.isEmpty ? [] : Array(points.suffix(1)) + forecast
                let values = (points + forecast).map(\.value)
                let low = values.min() ?? 0
                let span = (values.max() ?? 0) - low
                let color = series.graphForegroundColor.toSwiftUIColor

                ForEach(points.filter { $0.date >= Date.now.addingTimeInterval(-domain) }) { point in
                    LineMark(x: .value("Date", point.date),
                             y: .value("Value", span > 0 ? (point.value - low) / span : 0.5),
                             series: .value("Metric", metric.descriptor.code))
                        .foregroundStyle(color)
                }
                ForEach(forecastLine) { point in
                    LineMark(x: .value("Date", point.date),
                             y: .value("Value", span > 0 ? (point.value - low) / span : 0.5),
                             series: .value("Metric", "\(metric.descriptor.code) forecast"))
                        .foregroundStyle(color.opacity(0.75))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 4]))
                }
            }
        }
    }
}

private extension Location {
    func widgetForecast(for metric: LocationDataMetric) -> [MetricPoint] {
        guard let series = settings.graphSettings.series.first(where: { $0.usgsGraphedElement == metric.descriptor }),
              series.showsForecast ?? true else { return [] }
        return upcomingForecast(forCode: metric.descriptor.code, latest: metric.latestPoint)
    }

    func widgetOutlook(for metric: LocationDataMetric) -> ForecastOutlook? {
        guard let latest = metric.latestPoint else { return nil }
        return ForecastOutlook(latest: latest, forecast: widgetForecast(for: metric), kind: metric.kind)
    }
}

public struct SmallWidgetView: View {
    public let data: Location
    
    public init(data: Location) {
        self.data = data
    }
    
    public var body: some View {
        ZStack {
            VStack {
                Text(data.settings.widgetSettings.titleOverride ?? data.displayTitle)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .bold()
                    .shadow(radius: 4)
                Spacer()
            }
            
            VStack {
                Spacer()
                Chart {
                    WidgetSeriesMarks(data: data)
                }
                .chartYScale(domain: 0 ... 1)
                .chartYAxis(.hidden)
                .chartXAxis(.hidden)
                .frame(height: 40)
            }
            
            HStack {
                ForEach(data.settings.displaySettings.series, id: \.self) { series in
                    Spacer()
                    if let metric = data.metrics.first(where: { $0.descriptor.code == series.metric.code }),
                       let val = metric.descriptorSpecificCurrentValueString {
                        let label = series.labelOverride ?? metric.descriptorSpecificLabelShort
                        VStack(spacing: 2) {
                            Text(val)
                                .font(.title2)
                                .bold()
                                .shadow(radius: 8)
                            Text(label)
                                .font(.caption)
                                .bold()
                                .shadow(radius: 4)
                        }
                        Spacer()
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }
}

public struct MediumWidgetView: View {
    public let data: Location
    
    public init(data: Location) {
        self.data = data
    }
    
    public var body: some View {
        ZStack {
            VStack {
                Spacer()
                Chart {
                    WidgetSeriesMarks(data: data)
                }
                .chartYScale(domain: 0 ... 1)
                .chartYAxis(.hidden)
                .chartXAxis(.visible)
                .chartXAxis {
                    AxisMarks(values: .stride(by: Calendar.Component.day, count: data.settings.graphSettings.domainDays >= 5 ? 2 : 1)) {
                        AxisValueLabel()
                            .foregroundStyle(Color("GraphAxisForeground"))
                            .font(.system(size: 10))
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.2, dash: [3]))
                            .foregroundStyle(Color("GraphAxisForeground"))
                        AxisTick(stroke: StrokeStyle(lineWidth: 0.2, dash: [3]))
                            .foregroundStyle(Color("GraphAxisForeground"))
                    }
                }
                .frame(height: 75)
            }
            VStack(alignment: .center) {
                Text(data.settings.widgetSettings.titleOverride ?? data.displayTitle)
                    .font(.system(size: 12, weight: .bold))
                    .multilineTextAlignment(.center)
                    .shadow(radius: 4)
                    .foregroundStyle(.white)
                    .padding()
                Spacer()
            }
            HStack {
                ForEach(data.settings.displaySettings.series, id: \.self) { series in
                    Spacer()
                    if let metric = data.metrics.first(where: { $0.descriptor.code == series.metric.code }),
                       let val = metric.descriptorSpecificCurrentValueString {
                        let label = series.labelOverride ?? metric.descriptorSpecificLabelShort
                        VStack(spacing: 2) {
                            Text(val)
                                .font(.system(size: 36, weight: .bold))
                                .shadow(radius: 8)
                            Text(label)
                                .font(.system(size: 12, weight: .bold))
                                .shadow(radius: 4)
                            if let outlook = data.widgetOutlook(for: metric) {
                                Label(outlook.shortText, systemImage: outlook.symbol)
                                    .labelStyle(.titleAndIcon)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .shadow(radius: 4)
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }
}

#Preview("Medium") {
    MediumWidgetView(data: Location.sampleData)
        .padding()
        .frame(height: 150)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color("TopGradient"), Color("BottomGradient")], startPoint: .top, endPoint: .bottom))
        }
        .padding()
        .shadow(radius: 8)
}

#Preview("Medium, forecast") {
    MediumWidgetView(data: .sampleWithForecast)
        .padding()
        .frame(height: 150)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color("TopGradient"), Color("BottomGradient")], startPoint: .top, endPoint: .bottom))
        }
        .padding()
}

#Preview("Small") {
    SmallWidgetView(data: Location.sampleData)
        .padding()
        .frame(width: 150, height: 150)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color("TopGradient"), Color("BottomGradient")], startPoint: .top, endPoint: .bottom))
        }
        .padding()
        .shadow(radius: 8)
}
