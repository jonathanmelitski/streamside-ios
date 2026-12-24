//
//  GraphWindow.swift
//  USGS
//

import Foundation

/// The stretch of time a graph shows.
struct GraphWindow: Equatable {
    var start: Date
    var length: TimeInterval

    /// Gages report about every 15 minutes, so this is around 24 readings. Any closer shows only the gaps between them.
    static let shortest: TimeInterval = 6 * 60 * 60

    var end: Date { start.addingTimeInterval(length) }
    var range: ClosedRange<Date> { start...end }

    func date(at fraction: Double) -> Date {
        start.addingTimeInterval(length * fraction)
    }

    func shifted(by interval: TimeInterval) -> GraphWindow {
        GraphWindow(start: start.addingTimeInterval(interval), length: length)
    }

    /// Kept inside the full graph, and no shorter than the closest zoom.
    func limited(to full: GraphWindow) -> GraphWindow {
        let length = min(max(length, Self.shortest), full.length)
        let latestStart = full.end.addingTimeInterval(-length)
        return GraphWindow(start: max(full.start, min(start, latestStart)), length: length)
    }

    /// Zooms while keeping `date` at the same place on screen.
    func zoomed(toLength newLength: TimeInterval, keeping date: Date, at fraction: Double, within full: GraphWindow) -> GraphWindow {
        let length = min(max(newLength, Self.shortest), full.length)
        return GraphWindow(start: date.addingTimeInterval(-length * fraction), length: length).limited(to: full)
    }
}

/// Where the time axis has lines and labels. Always at round times, so they stay on the same moments as the graph scrolls.
struct GraphTimeAxis {
    private(set) var lines: [Date] = []
    private(set) var labels: [Date] = []
    let showsHours: Bool

    init(window: GraphWindow, calendar: Calendar = .current) {
        let hour: TimeInterval = 60 * 60
        let day = 24 * hour

        // Never more than about seven labels.
        let hourStep: Int? = switch window.length {
        case ...(7 * hour): 1
        case ...(14 * hour): 2
        case ...(21 * hour): 3
        case ...(42 * hour): 6
        case ...(3.5 * day): 12
        default: nil
        }
        showsHours = hourStep != nil

        let range = window.range
        var midnight = calendar.startOfDay(for: window.start)
        while midnight <= window.end {
            if let hourStep {
                for value in stride(from: 0, to: 24, by: hourStep) {
                    if let date = calendar.date(bySettingHour: value, minute: 0, second: 0, of: midnight), range.contains(date) {
                        lines.append(date)
                        labels.append(date)
                    }
                }
            } else {
                if range.contains(midnight) {
                    lines.append(midnight)
                }
                // A day's name goes in the middle of the day.
                let isLabeled = window.length <= 8.5 * day || (calendar.ordinality(of: .day, in: .era, for: midnight) ?? 0).isMultiple(of: 2)
                if isLabeled, let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: midnight), range.contains(noon) {
                    labels.append(noon)
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: midnight) else { break }
            midnight = next
        }
    }

    /// Midnight is labeled with the day that starts there.
    func label(for date: Date, calendar: Calendar = .current) -> String {
        if showsHours, calendar.component(.hour, from: date) != 0 {
            return date.formatted(.dateTime.hour())
        }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }
}
