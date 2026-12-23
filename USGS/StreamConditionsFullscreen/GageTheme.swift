//
//  GageTheme.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

enum GageCondition: Int, Comparable {
    case muchBelow, below, normal, above, muchAbove

    static func < (lhs: GageCondition, rhs: GageCondition) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var color: Color {
        switch self {
        case .muchBelow: .red
        case .below: .orange
        case .normal: .green
        case .above: .teal
        case .muchAbove: .blue
        }
    }

    func label(for wording: MetricKind.Wording) -> String {
        switch (wording, self) {
        case (.flow, .muchBelow): "Much below normal"
        case (.flow, .below): "Below normal"
        case (.flow, .normal): "Normal"
        case (.flow, .above): "Above normal"
        case (.flow, .muchAbove): "Much above normal"
        case (.temperature, .muchBelow): "Much colder than usual"
        case (.temperature, .below): "Colder than usual"
        case (.temperature, .normal): "Typical"
        case (.temperature, .above): "Warmer than usual"
        case (.temperature, .muchAbove): "Much warmer than usual"
        case (.level, .muchBelow): "Much lower than usual"
        case (.level, .below): "Lower than usual"
        case (.level, .normal): "Typical"
        case (.level, .above): "Higher than usual"
        case (.level, .muchAbove): "Much higher than usual"
        }
    }
}

enum GageTheme {
    static let horizontalPadding: CGFloat = 20
    static let mapHeight: CGFloat = 230
    static let staleReadingInterval: TimeInterval = 2 * 60 * 60
}

struct ConditionDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}

struct SizedMapContainer<Content: View>: View {
    @ViewBuilder var content: () -> Content

    @State private var hasSize = false

    var body: some View {
        Color.clear
            .overlay {
                if hasSize {
                    content()
                }
            }
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.size.width > 0 && proxy.size.height > 0
            } action: { newValue in
                hasSize = newValue
            }
    }
}
