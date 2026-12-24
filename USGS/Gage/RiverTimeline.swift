//
//  RiverTimeline.swift
//  USGS
//

import SwiftUI
import USGSShared

/// Readings over time as the surface of the water, so a report's picture is also its graph.
struct RiverTimeline {
    let surface: RiverSurface
    let start: Date
    let end: Date
    private let middle: Double
    private let spread: Double

    /// `alongside` holds other values that will be drawn on the same scale.
    init(points: [MetricPoint], alongside: [Double] = [], kind: MetricKind) {
        let values = points.map(\.value) + alongside
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        // A river that barely changes should look like it.
        let smallest: Double = switch kind.trendThresholds {
        case .relative(_, let fast): abs(high) * fast
        case .absolute(_, let fast): fast
        }
        let middle = (high + low) / 2
        let spread = max(high - low, smallest, .ulpOfOne)
        self.middle = middle
        self.spread = spread
        self.start = points.first?.date ?? .now
        self.end = points.last?.date ?? .now

        guard let first = points.first, let last = points.last, last.date > first.date else {
            surface = RiverSurface(level: Self.level(of: points.first?.value ?? middle, middle: middle, spread: spread))
            return
        }
        let count = 96
        let duration = last.date.timeIntervalSince(first.date)
        var levels: [Double] = []
        var index = 0
        for step in 0..<count {
            let date = first.date.addingTimeInterval(duration * Double(step) / Double(count - 1))
            while index < points.count - 2, points[index + 1].date < date {
                index += 1
            }
            let from = points[index]
            let to = points[index + 1]
            let gap = to.date.timeIntervalSince(from.date)
            let progress: Double = gap > 0 ? min(1, max(0, date.timeIntervalSince(from.date) / gap)) : 1
            let value: Double = from.value + (to.value - from.value) * progress
            levels.append(Self.level(of: value, middle: middle, spread: spread))
        }
        // Forecasts come hours apart, so round off the corners.
        var smooth: [Double] = []
        for index in levels.indices {
            let window = levels[max(0, index - 1)...min(count - 1, index + 1)]
            smooth.append(window.reduce(0, +) / Double(window.count))
        }
        surface = RiverSurface(levels: smooth)
    }

    /// Leaves water below the lowest value and air above the highest.
    private static func level(of value: Double, middle: Double, spread: Double) -> Double {
        0.55 + 0.75 * (value - middle) / spread
    }

    func level(of value: Double) -> Double {
        Self.level(of: value, middle: middle, spread: spread)
    }

    /// From 0 at the leading edge to 1 at the trailing edge.
    func position(of date: Date) -> Double {
        let duration = end.timeIntervalSince(start)
        guard duration > 0 else { return 0 }
        return min(1, max(0, date.timeIntervalSince(start) / duration))
    }

    func date(at position: Double) -> Date {
        start.addingTimeInterval(end.timeIntervalSince(start) * position)
    }

    /// The middle of every day with room for its name.
    var middays: [Date] {
        var result: [Date] = []
        var day = Calendar.current.startOfDay(for: start)
        while day < end, result.count < 14 {
            let midday = day.addingTimeInterval(12 * 60 * 60)
            if midday > start, midday < end, (0.05...0.95).contains(position(of: midday)) {
                result.append(midday)
            }
            guard let next = Calendar.current.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }
}

extension GageStatus {
    /// Where the forecast changes direction, leaving out wiggles too small to matter.
    var forecastTurns: [MetricPoint] {
        guard let latest else { return [] }
        let upcoming = forecast.filter { $0.date > latest.date }
        var turns: [MetricPoint] = []
        var extreme = latest
        var isRising: Bool?
        for point in upcoming {
            let change = point.value - extreme.value
            let needed: Double = switch kind.trendThresholds {
            case .relative(_, let fast): abs(extreme.value) * fast
            case .absolute(_, let fast): fast
            }
            switch isRising {
            case nil:
                if abs(change) > needed {
                    isRising = change > 0
                    extreme = point
                }
            case true?:
                if change >= 0 {
                    extreme = point
                } else if -change > needed {
                    turns.append(extreme)
                    isRising = false
                    extreme = point
                }
            case false?:
                if change <= 0 {
                    extreme = point
                } else if change > needed {
                    turns.append(extreme)
                    isRising = true
                    extreme = point
                }
            }
        }
        return turns
    }
}

/// A named point on the water.
struct RiverMarker: View {
    let text: String
    let x: Double
    let surface: RiverSurface
    let size: CGSize
    /// The point the page is about.
    var isMain = false

    var body: some View {
        let point = CGPoint(x: size.width * CGFloat(x), y: surface.y(at: x, in: size.height))
        let width: CGFloat = 150
        // Kept on screen when the point is near an edge.
        let labelX = min(max(point.x, width / 2), max(width / 2, size.width - width / 2))
        let alignment: Alignment = x > 0.8 ? .trailing : x < 0.2 ? .leading : .center

        ZStack {
            Circle()
                .fill(.white)
                .frame(width: isMain ? 14 : 8, height: isMain ? 14 : 8)
                .position(x: min(max(point.x, 8), size.width - 8), y: point.y)
            Text(text)
                .font(isMain ? .headline : .subheadline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .frame(width: width, alignment: alignment)
                .position(x: labelX, y: point.y - 22)
        }
    }
}

/// Day names along the bottom of the picture.
struct RiverDays: View {
    let timeline: RiverTimeline
    let size: CGSize

    var body: some View {
        ForEach(timeline.middays, id: \.self) { day in
            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.caption)
                .opacity(0.8)
                .fixedSize()
                .position(x: size.width * CGFloat(timeline.position(of: day)), y: size.height - 8)
        }
    }
}
