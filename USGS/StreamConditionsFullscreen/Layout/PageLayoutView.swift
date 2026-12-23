//
//  PageLayoutView.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import UniformTypeIdentifiers
import USGSShared

enum LayoutDragging: Equatable {
    case item(UUID)
    case section(UUID)
}

enum LayoutDropTarget: Hashable {
    case item(PageLayout.Destination)
    case section(PageLayout.SectionDestination)
}

struct PageLayoutView: View {
    let location: Location
    let statistics: DailyStatistics?
    @Binding var layout: PageLayout
    let canEdit: Bool
    @Binding var isEditing: Bool
    var editItem: (LayoutItem) -> Void = { _ in }
    var editSection: (LayoutSection) -> Void = { _ in }

    @State private var dragging: LayoutDragging?
    @State private var dropTarget: LayoutDropTarget?
    @State private var sizes: [UUID: CGSize] = [:]
    @State private var completedDrops = 0
    @State private var additions = 0

    var body: some View {
        VStack(alignment: .leading, spacing: isEditing ? 20 : 28) {
            ForEach(layout.sections) { section in
                sectionView(section)
            }

            if isEditing {
                Menu {
                    AddSectionMenuContent(location: location) { section in
                        withAnimation(.snappy) {
                            layout.appendSection(section)
                        }
                        additions += 1
                    }
                } label: {
                    AddSlot(title: "Add section")
                }
                .overlay(alignment: .top) {
                    if let last = layout.sections.last, dropTarget == .section(.after(sectionID: last.id)) {
                        InsertionBar(axis: .horizontal).offset(y: -10)
                    }
                }
                .onDrop(of: [.text], delegate: delegate(for: .layoutEnd))
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: completedDrops)
        .sensoryFeedback(.impact(weight: .light), trigger: additions)
        .onChange(of: isEditing) {
            if !isEditing {
                dragging = nil
                dropTarget = nil
            }
        }
    }

    // MARK: Sections

    private func sectionView(_ section: LayoutSection) -> some View {
        VStack(alignment: .leading, spacing: isEditing ? 12 : 20) {
            if section.hasHeader {
                sectionHeader(section)
            }

            ForEach(section.rows) { row in
                rowView(row, in: section)
            }

            if isEditing {
                Menu {
                    AddBlockMenuContent(location: location, sectionReading: section.metricCode) { item in
                        add(item, at: .sectionEnd(sectionID: section.id))
                    }
                } label: {
                    AddSlot(title: section.hasHeader ? "Add to \(section.title ?? "section")" : "Add block")
                }
                .overlay(alignment: .top) {
                    if dropTarget == .item(.sectionEnd(sectionID: section.id)) {
                        InsertionBar(axis: .horizontal).offset(y: -7)
                    }
                }
                .onDrop(of: [.text], delegate: delegate(for: .sectionEnd(sectionID: section.id)))
            }
        }
        .opacity(dragging == .section(section.id) && dropTarget != nil ? 0.4 : 1)
        .overlay(alignment: .top) {
            if dropTarget == .section(.before(sectionID: section.id)) {
                InsertionBar(axis: .horizontal).offset(y: -11)
            }
        }
        .overlay(alignment: .bottom) {
            if dropTarget == .section(.after(sectionID: section.id)) {
                InsertionBar(axis: .horizontal).offset(y: 11)
            }
        }
    }

    @ViewBuilder
    private func sectionHeader(_ section: LayoutSection) -> some View {
        let label = Label(section.title ?? "Section", systemImage: section.icon ?? "square.grid.2x2")
            .font(.headline)

        if isEditing {
            HStack(spacing: 12) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.secondary)
                label
                Spacer(minLength: 8)
                Image(systemName: "slider.horizontal.3")
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { editSection(section) }
            .onDrag {
                dragging = .section(section.id)
                return NSItemProvider(object: "section:\(section.id.uuidString)" as NSString)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { record($0, for: section.id) }
            .overlay(alignment: .bottom) {
                if dropTarget == .item(.sectionStart(sectionID: section.id)) {
                    InsertionBar(axis: .horizontal).offset(y: 8)
                }
            }
            .onDrop(of: [.text], delegate: delegate(for: .sectionHeader(sectionID: section.id)))
            .accessibilityElement(children: .combine)
            .accessibilityHint("Edit section")
            .accessibilityAddTraits(.isButton)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Divider()
                label
            }
        }
    }

    // MARK: Rows

    private func rowView(_ row: LayoutRow, in section: LayoutSection) -> some View {
        let valueIDs = row.items.filter { $0.kind == .value && $0.statistic == nil }.map(\.id)
        return HStack(alignment: .top, spacing: 16) {
            ForEach(Array(row.items.enumerated()), id: \.element.id) { index, item in
                if index > 0 && !isEditing {
                    Divider()
                }
                itemView(item, row: row, defaultStatistic: .defaultStatistic(position: valueIDs.firstIndex(of: item.id) ?? 0,
                                                                             count: max(valueIDs.count, 1)))
            }

            if isEditing, !row.isFull, let last = row.items.last {
                Menu {
                    AddBlockMenuContent(location: location, sectionReading: section.metricCode, allowsFullWidth: false) { item in
                        add(item, at: .beside(itemID: last.id, side: .trailing))
                    }
                } label: {
                    AddSlot(title: nil)
                        .frame(width: 44)
                        .frame(maxHeight: .infinity)
                }
                .accessibilityLabel("Add beside")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .top) {
            if dropTarget == .item(.newRow(rowID: row.id, edge: .above)) {
                InsertionBar(axis: .horizontal).offset(y: -7)
            }
        }
        .overlay(alignment: .bottom) {
            if dropTarget == .item(.newRow(rowID: row.id, edge: .below)) {
                InsertionBar(axis: .horizontal).offset(y: 7)
            }
        }
    }

    private func itemView(_ item: LayoutItem, row: LayoutRow, defaultStatistic: DashboardValueStatistic) -> some View {
        LayoutItemView(item: item,
                       location: location,
                       statistics: statistics,
                       defaultStatistic: defaultStatistic,
                       canEdit: canEdit,
                       isEditing: isEditing,
                       enterEditing: { withAnimation(.snappy) { isEditing = true } },
                       edit: { editItem(item) },
                       remove: { withAnimation(.snappy) { layout.remove(item.id) } },
                       beginDrag: { dragging = .item(item.id) },
                       saveShowsForecast: { shows in layout.update(item.id) { $0.showsForecast = shows } })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(dragging == .item(item.id) && dropTarget != nil ? 0.4 : 1)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { record($0, for: item.id) }
        .overlay(alignment: .leading) {
            if dropTarget == .item(.beside(itemID: item.id, side: .leading)) {
                InsertionBar(axis: .vertical).offset(x: -10)
            }
        }
        .overlay(alignment: .trailing) {
            if dropTarget == .item(.beside(itemID: item.id, side: .trailing)) {
                InsertionBar(axis: .vertical).offset(x: 10)
            }
        }
        .onDrop(of: [.text], delegate: delegate(for: .item(itemID: item.id, rowID: row.id)))
        .id(item.id)
    }

    // MARK: Actions

    private func add(_ item: LayoutItem, at destination: PageLayout.Destination) {
        withAnimation(.snappy) {
            _ = layout.insert(item, at: destination)
        }
        additions += 1
    }

    private func record(_ size: CGSize, for id: UUID) {
        if sizes[id] != size {
            sizes[id] = size
        }
    }

    private func delegate(for zone: LayoutDropZone) -> LayoutDropDelegate {
        LayoutDropDelegate(zone: zone,
                           sizes: sizes,
                           layout: $layout,
                           dragging: $dragging,
                           dropTarget: $dropTarget,
                           completedDrops: $completedDrops)
    }
}

private struct AddSlot: View {
    let title: String?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus")
                .fontWeight(.semibold)
            if let title {
                Text(title)
                    .lineLimit(1)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.accentColor)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        .contentShape(Rectangle())
    }
}

private struct InsertionBar: View {
    let axis: Axis

    var body: some View {
        Capsule()
            .fill(Color.accentColor)
            .frame(width: axis == .vertical ? 4 : nil, height: axis == .horizontal ? 4 : nil)
            .frame(maxWidth: axis == .horizontal ? .infinity : nil, maxHeight: axis == .vertical ? .infinity : nil)
            .transition(.opacity)
            .allowsHitTesting(false)
    }
}

enum LayoutDropZone {
    case item(itemID: UUID, rowID: UUID)
    case sectionHeader(sectionID: UUID)
    case sectionEnd(sectionID: UUID)
    case layoutEnd
}

private struct LayoutDropDelegate: DropDelegate {
    let zone: LayoutDropZone
    let sizes: [UUID: CGSize]
    @Binding var layout: PageLayout
    @Binding var dragging: LayoutDragging?
    @Binding var dropTarget: LayoutDropTarget?
    @Binding var completedDrops: Int

    private static let sideFraction: CGFloat = 0.3

    private func target(for info: DropInfo) -> LayoutDropTarget? {
        switch dragging {
        case .item(let itemID):
            return itemTarget(itemID, info: info).map(LayoutDropTarget.item)
        case .section(let sectionID):
            return sectionTarget(sectionID, info: info).map(LayoutDropTarget.section)
        case nil:
            return nil
        }
    }

    private func itemTarget(_ itemID: UUID, info: DropInfo) -> PageLayout.Destination? {
        let destination: PageLayout.Destination?
        switch zone {
        case .item(let targetID, let rowID):
            let size = sizes[targetID] ?? .zero
            let location = info.location
            if size.width > 0 {
                let fraction = location.x / size.width
                if fraction < Self.sideFraction || fraction > 1 - Self.sideFraction {
                    let beside: PageLayout.Destination = .beside(itemID: targetID, side: fraction < 0.5 ? .leading : .trailing)
                    if layout.canMove(itemID, to: beside) {
                        return beside
                    }
                }
            }
            destination = .newRow(rowID: rowID, edge: location.y < size.height / 2 ? .above : .below)
        case .sectionHeader(let sectionID):
            destination = .sectionStart(sectionID: sectionID)
        case .sectionEnd(let sectionID):
            destination = .sectionEnd(sectionID: sectionID)
        case .layoutEnd:
            destination = layout.sections.last.map { .sectionEnd(sectionID: $0.id) }
        }
        guard let destination, layout.canMove(itemID, to: destination) else { return nil }
        return destination
    }

    private func sectionTarget(_ sectionID: UUID, info: DropInfo) -> PageLayout.SectionDestination? {
        let destination: PageLayout.SectionDestination?
        switch zone {
        case .sectionHeader(let targetID):
            let height = sizes[targetID]?.height ?? 0
            destination = info.location.y < height / 2 ? .before(sectionID: targetID) : .after(sectionID: targetID)
        case .item(let itemID, _):
            guard let target = layout.section(containing: itemID) else { return nil }
            let height = sizes[itemID]?.height ?? 0
            destination = info.location.y < height / 2 ? .before(sectionID: target.id) : .after(sectionID: target.id)
        case .sectionEnd(let targetID):
            destination = .after(sectionID: targetID)
        case .layoutEnd:
            destination = layout.sections.last.map { .after(sectionID: $0.id) }
        }
        guard let destination, layout.canMoveSection(sectionID, to: destination) else { return nil }
        return destination
    }

    func validateDrop(info: DropInfo) -> Bool {
        dragging != nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let target = target(for: info)
        if target != dropTarget {
            withAnimation(.snappy(duration: 0.15)) {
                dropTarget = target
            }
        }
        return DropProposal(operation: target == nil ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) {
        withAnimation(.snappy(duration: 0.15)) {
            dropTarget = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            dropTarget = nil
            dragging = nil
        }
        guard let dragging, let target = target(for: info) else { return false }
        var moved = false
        withAnimation(.snappy) {
            switch (dragging, target) {
            case (.item(let itemID), .item(let destination)):
                moved = layout.move(itemID, to: destination)
            case (.section(let sectionID), .section(let destination)):
                moved = layout.moveSection(sectionID, to: destination)
            default:
                moved = false
            }
        }
        if moved {
            completedDrops += 1
        }
        return moved
    }
}

#Preview("Editing") {
    @Previewable @State var layout = PageLayout(sections: [
        LayoutSection(rows: [LayoutRow(items: [LayoutItem(kind: .reading, metricCode: "00060")])]),
        .standard(metricCode: "00010", title: "Water temperature", icon: "thermometer.medium"),
    ])
    @Previewable @State var isEditing = true
    ScrollView {
        PageLayoutView(location: .sampleData,
                       statistics: .sample,
                       layout: $layout,
                       canEdit: true,
                       isEditing: $isEditing)
            .padding(20)
    }
}
