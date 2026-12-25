//
//  SheetBehavior.swift
//  USGS
//

import SwiftUI

extension EnvironmentValues {
    /// Whether the sheet is at its smallest, where a page shows only a summary of itself.
    @Entry var isSheetCompact = false
}

/// How every sheet over the map behaves, so they all feel like the same one.
extension View {
    /// For what's presented: its stops, how it drags, and that the map stays usable behind it.
    func sheetOverMap(stop: Binding<SheetStop>) -> some View {
        self
            .presentationDetents(Set(SheetStop.allCases.map(\.detent)), selection: Binding(get: {
                stop.wrappedValue.detent
            }, set: {
                stop.wrappedValue = SheetStop($0)
            }))
            .presentationBackgroundInteraction(.enabled(upThrough: SheetStop.middle.detent))
            // Swiping anywhere on a page moves the sheet first. The page only scrolls once the sheet is all the way up,
            // and pulling down from the top of the page lowers it again.
            .presentationContentInteraction(.resizes)
            .presentationDragIndicator(.visible)
            .presentationBackground(Color(uiColor: .systemBackground))
            .interactiveDismissDisabled()
    }

    /// For what's inside it: tells pages when the sheet is lowered, and raises it when they tap it.
    func sheetPage(raise: @escaping () -> Void) -> some View {
        modifier(SheetPage(raise: raise))
    }
}

private struct SheetPage: ViewModifier {
    let raise: () -> Void

    @State private var isCompact = false

    /// Between the peek and middle stops, so pages fill in as the sheet is dragged up rather than after it lands.
    private nonisolated static let compactHeight: CGFloat = 180

    func body(content: Content) -> some View {
        content
            // Without a minimum, a page taller than the sheet would be centered, pushing its top out of sight.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: Bool.self) { $0.size.height < Self.compactHeight } action: { isCompact = $0 }
            .animation(.easeOut(duration: 0.15), value: isCompact)
            // Buttons in the lowered sheet still get their own taps first.
            .contentShape(Rectangle())
            .gesture(TapGesture().onEnded { raise() }, including: isCompact ? .all : .subviews)
            .environment(\.isSheetCompact, isCompact)
    }
}
