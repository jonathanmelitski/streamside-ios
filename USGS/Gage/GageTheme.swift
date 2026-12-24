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

    /// Green is right where it should be, blue is a little off but fine, and red is extreme in either direction.
    var color: Color {
        switch self {
        case .normal: .green
        case .below, .above: .blue
        case .muchBelow, .muchAbove: .red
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
    static let staleReadingInterval: TimeInterval = 2 * 60 * 60
}
