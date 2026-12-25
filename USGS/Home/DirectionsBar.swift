//
//  DirectionsBar.swift
//  USGS
//

import SwiftUI

extension View {
    /// Puts Directions in a toolbar at the bottom of a page, the same way everywhere.
    func directionsBar(isHidden: Bool = false, open: @escaping () -> Void) -> some View {
        modifier(DirectionsBar(isHidden: isHidden, open: open))
    }
}

private struct DirectionsBar: ViewModifier {
    let isHidden: Bool
    let open: () -> Void

    func body(content: Content) -> some View {
        // Only for the bottom toolbar. Pages have their own headers.
        NavigationStack {
            content
                .toolbarVisibility(.hidden, for: .navigationBar)
                .toolbarVisibility(isHidden ? .hidden : .visible, for: .bottomBar)
                .toolbar { toolbar }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                button
                    .buttonStyle(.glassProminent)
                    .tint(.indigo)
            }
        } else {
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                button
                    .tint(.indigo)
            }
        }
    }

    private var button: some View {
        Button("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill", action: open)
            .labelStyle(.iconOnly)
            .fontWeight(.semibold)
    }
}

#Preview {
    Text("Page")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .directionsBar {}
}
