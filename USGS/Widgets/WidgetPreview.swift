//
//  WidgetPreview.swift
//  USGS
//

import SwiftUI
import USGSShared

/// A gage's widget as it looks on the Home Screen.
struct WidgetPreview: View {
    enum Size: CaseIterable {
        case small, medium

        var title: String {
            switch self {
            case .small: "Small"
            case .medium: "Medium"
            }
        }
    }

    let location: Location
    let size: Size

    var body: some View {
        let style = location.settings.widgetSettings

        Group {
            switch size {
            case .small: SmallWidgetView(data: location)
            case .medium: MediumWidgetView(data: location)
            }
        }
        .padding()
        .frame(maxWidth: size == .small ? 158 : 364)
        .frame(height: 158)
        .background {
            LinearGradient(colors: [style.topColor.toSwiftUIColor, style.bottomColor.toSwiftUIColor], startPoint: .top, endPoint: .bottom)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        // Widgets on the Home Screen don't grow with the app's text.
        .dynamicTypeSize(.large)
    }
}

#Preview {
    WidgetPreview(location: .sampleWithForecast, size: .medium)
}
