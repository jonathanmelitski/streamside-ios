//
//  RiverScene.swift
//  USGS
//

import SwiftUI
import USGSShared

/// The top of the water from left to right, as levels from 0 to 1.
struct RiverSurface {
    /// Kept clear above the highest level, for labels that sit on the water.
    static let headroom: CGFloat = 44

    let levels: [Double]

    init(level: Double) {
        levels = [level]
    }

    init(levels: [Double]) {
        self.levels = levels
    }

    /// `x` runs from 0 at the leading edge to 1 at the trailing edge.
    func level(at x: Double) -> Double {
        guard levels.count > 1 else { return levels.first ?? 0 }
        let position = min(1, max(0, x)) * Double(levels.count - 1)
        let index = min(Int(position), levels.count - 2)
        let progress = position - Double(index)
        return levels[index] + (levels[index + 1] - levels[index]) * progress
    }

    static func y(ofLevel level: Double, in height: CGFloat) -> CGFloat {
        headroom + max(0, height - headroom) * (1 - level)
    }

    func y(at x: Double, in height: CGFloat) -> CGFloat {
        Self.y(ofLevel: level(at: x), in: height)
    }
}

/// Water that rises into place when it appears, then barely moves, with a few faint bubbles drifting up through it.
struct RiverScene: View {
    let surface: RiverSurface
    let tone: ReportTone
    /// Always underwater, for whatever sits below the picture.
    let floorHeight: CGFloat

    @State private var appeared = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var isStill: Bool {
        reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill || scenePhase != .active)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(appeared)
            Canvas { context, size in
                draw(in: context, size: size, time: isStill ? 0 : elapsed, rise: isStill ? 1 : Self.rise(after: elapsed))
            }
        }
        .accessibilityHidden(true)
    }

    /// Waits for the page to finish growing out of its card, then eases out.
    private static func rise(after elapsed: TimeInterval) -> Double {
        let progress = min(1, max(0, (elapsed - 0.55) / 1.3))
        return 1 - pow(1 - progress, 3)
    }

    private func draw(in context: GraphicsContext, size: CGSize, time: Double, rise: Double) {
        let pictureHeight = max(0, size.height - floorHeight)
        func waterline(_ x: CGFloat, swell: Double, phase: Double) -> CGFloat {
            let settled: CGFloat = surface.y(at: Double(x / max(1, size.width)), in: pictureHeight)
            let y: CGFloat = pictureHeight + (settled - pictureHeight) * CGFloat(rise)
            let wave: Double = sin(Double(x) / 52 + time * 0.45 + phase)
            return y + CGFloat(swell * wave)
        }
        func water(swell: Double, phase: Double, lift: CGFloat) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            for x in stride(from: CGFloat(0), through: size.width + 4, by: 4) {
                path.addLine(to: CGPoint(x: x, y: waterline(x, swell: swell, phase: phase) - lift))
            }
            path.addLine(to: CGPoint(x: size.width + 4, y: size.height))
            path.closeSubpath()
            return path
        }

        context.fill(water(swell: 5, phase: 2.4, lift: 6), with: .color(tone.color.opacity(0.45)))
        let front = water(swell: 3, phase: 0, lift: 0)
        context.fill(front, with: .linearGradient(Gradient(colors: [tone.color, tone.color.mix(with: .black, by: 0.35)]),
                                                  startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))

        for index in 0..<18 {
            let duration = 20 + 20 * Self.random(index, 1)
            let progress = (time / duration + Self.random(index, 2)).truncatingRemainder(dividingBy: 1)
            let radius = CGFloat(2 + 6 * pow(Self.random(index, 3), 2))
            let sway = CGFloat(8 * sin(time * 0.3 + Double(index)))
            let x: CGFloat = size.width * CGFloat(Self.random(index, 4)) + sway
            let top: CGFloat = waterline(x, swell: 3, phase: 0) + radius
            let y: CGFloat = size.height + (top - size.height) * CGFloat(progress)
            // Fades in from the bottom and out just under the surface.
            let fade: Double = min(1, progress * 6) * min(1, (1 - progress) * 6)
            let bubble = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            context.fill(bubble, with: .color(.white.opacity(0.08 * fade)))
            context.stroke(bubble, with: .color(.white.opacity(0.2 * fade)), lineWidth: 0.75)
        }
    }

    /// The same scattered value from 0 to 1 every time, so bubbles keep their paths from frame to frame.
    private static func random(_ index: Int, _ salt: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }
}
