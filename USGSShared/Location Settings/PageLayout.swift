//
//  PageLayout.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import Foundation

public struct GraphOptions: Codable, Hashable, Sendable {
    public static let dayChoices = [1, 2, 3, 5, 7]

    public var days: Int
    public var showsNormalRange: Bool
    public var color: CodableColor?
    public var fillsArea: Bool
    public var startsAtZero: Bool

    public init(days: Int = 7,
                showsNormalRange: Bool = true,
                color: CodableColor? = nil,
                fillsArea: Bool = false,
                startsAtZero: Bool = false) {
        self.days = days
        self.showsNormalRange = showsNormalRange
        self.color = color
        self.fillsArea = fillsArea
        self.startsAtZero = startsAtZero
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.days = min(7, max(1, (try? container.decodeIfPresent(Int.self, forKey: .days)) ?? 7))
        self.showsNormalRange = (try? container.decodeIfPresent(Bool.self, forKey: .showsNormalRange)) ?? true
        self.color = try? container.decodeIfPresent(CodableColor.self, forKey: .color)
        self.fillsArea = (try? container.decodeIfPresent(Bool.self, forKey: .fillsArea)) ?? false
        self.startsAtZero = (try? container.decodeIfPresent(Bool.self, forKey: .startsAtZero)) ?? false
    }
}

public struct LayoutItem: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case overview, reading, graph, value, heading

        public var requiresFullWidth: Bool {
            self == .overview
        }

        public var usesReading: Bool {
            switch self {
            case .reading, .graph, .value: true
            case .overview, .heading: false
            }
        }
    }

    public var id: UUID
    public var kind: Kind
    public var metricCode: String?
    public var statistic: DashboardValueStatistic?
    public var title: String?
    public var icon: String?
    public var graph: GraphOptions?
    /// Nil means on. Has no effect when the reading has no forecast.
    public var showsForecast: Bool?

    public init(id: UUID = UUID(),
                kind: Kind,
                metricCode: String? = nil,
                statistic: DashboardValueStatistic? = nil,
                title: String? = nil,
                icon: String? = nil,
                graph: GraphOptions? = nil,
                showsForecast: Bool? = nil) {
        self.id = id
        self.kind = kind
        self.metricCode = metricCode
        self.statistic = statistic
        self.title = title
        self.icon = icon
        self.graph = graph
        self.showsForecast = showsForecast
    }
}

public struct LayoutRow: Codable, Hashable, Identifiable, Sendable {
    public static let maximumItems = 3

    public var id: UUID
    public var items: [LayoutItem]

    public init(id: UUID = UUID(), items: [LayoutItem]) {
        self.id = id
        self.items = items
    }

    public var isFull: Bool {
        items.count >= Self.maximumItems || items.contains(where: { $0.kind.requiresFullWidth })
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.items = (try container.decodeIfPresent(SafeDecodedArray<LayoutItem>.self, forKey: .items))?.wrappedValue ?? []
    }
}

public struct LayoutSection: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var title: String?
    public var icon: String?
    public var metricCode: String?
    public var rows: [LayoutRow]

    public init(id: UUID = UUID(), title: String? = nil, icon: String? = nil, metricCode: String? = nil, rows: [LayoutRow] = []) {
        self.id = id
        self.title = title
        self.icon = icon
        self.metricCode = metricCode
        self.rows = rows
    }

    public var hasHeader: Bool {
        title != nil
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try? container.decodeIfPresent(String.self, forKey: .title)
        self.icon = try? container.decodeIfPresent(String.self, forKey: .icon)
        self.metricCode = try? container.decodeIfPresent(String.self, forKey: .metricCode)
        self.rows = ((try? container.decodeIfPresent(SafeDecodedArray<LayoutRow>.self, forKey: .rows))?.wrappedValue ?? [])
            .filter { !$0.items.isEmpty }
    }

    public static func standard(metricCode: String, title: String, icon: String) -> LayoutSection {
        LayoutSection(title: title, icon: icon, metricCode: metricCode, rows: [
            LayoutRow(items: [LayoutItem(kind: .reading, metricCode: metricCode)]),
            LayoutRow(items: [LayoutItem(kind: .graph, metricCode: metricCode)]),
            LayoutRow(items: [LayoutItem(kind: .value, metricCode: metricCode),
                              LayoutItem(kind: .value, metricCode: metricCode)]),
        ])
    }
}

public struct PageLayout: Codable, Hashable, Sendable {
    public enum Destination: Hashable, Sendable {
        public enum Side: Sendable { case leading, trailing }
        public enum Edge: Sendable { case above, below }

        case beside(itemID: UUID, side: Side)
        case newRow(rowID: UUID, edge: Edge)
        case sectionStart(sectionID: UUID)
        case sectionEnd(sectionID: UUID)
    }

    public enum SectionDestination: Hashable, Sendable {
        case before(sectionID: UUID)
        case after(sectionID: UUID)
    }

    public var sections: [LayoutSection]

    public init(sections: [LayoutSection]) {
        self.sections = sections
    }

    private enum CodingKeys: String, CodingKey {
        case sections, rows
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let sections = try? container.decodeIfPresent(SafeDecodedArray<LayoutSection>.self, forKey: .sections) {
            self.sections = sections.wrappedValue
        } else {
            let rows = (try? container.decodeIfPresent(SafeDecodedArray<LayoutRow>.self, forKey: .rows))?.wrappedValue ?? []
            self.sections = Self.sections(fromFlatRows: rows)
        }
        self.sections.removeAll(where: { !$0.hasHeader && $0.rows.isEmpty })
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sections, forKey: .sections)
    }

    static func sections(fromFlatRows rows: [LayoutRow]) -> [LayoutSection] {
        var result: [LayoutSection] = []
        var current = LayoutSection()
        for row in rows {
            if let heading = row.items.first(where: { $0.kind == .heading }) {
                if current.hasHeader || !current.rows.isEmpty {
                    result.append(current)
                }
                current = LayoutSection(id: heading.id, title: heading.title ?? "Section", icon: heading.icon)
                let others = row.items.filter { $0.kind != .heading }
                if !others.isEmpty {
                    current.rows.append(LayoutRow(id: row.id, items: others))
                }
            } else {
                current.rows.append(row)
            }
        }
        if current.hasHeader || !current.rows.isEmpty {
            result.append(current)
        }
        for index in result.indices where result[index].hasHeader {
            let codes = result[index].rows.flatMap(\.items).compactMap(\.metricCode)
            result[index].metricCode = Dictionary(grouping: codes, by: { $0 }).max(by: { $0.value.count < $1.value.count })?.key
        }
        return result
    }

    public static let standard = PageLayout(sections: [
        LayoutSection(id: stableID(section: 0), rows: [
            LayoutRow(id: stableID(row: 0), items: [LayoutItem(id: stableID(item: 0), kind: .overview)])
        ])
    ])

    static func stableID(row section: Int, _ block: Int = 0) -> UUID {
        stableID(kind: 1, section, block, 0)
    }

    static func stableID(item section: Int, _ block: Int = 0, _ position: Int = 0) -> UUID {
        stableID(kind: 2, section, block, position)
    }

    static func stableID(section: Int) -> UUID {
        stableID(kind: 3, section, 0, 0)
    }

    private static func stableID(kind: Int, _ section: Int, _ block: Int, _ position: Int) -> UUID {
        UUID(uuidString: String(format: "5354524D-%04X-%04X-%04X-%012X", kind, section, block, position))!
    }

    public func section(_ sectionID: UUID) -> LayoutSection? {
        sections.first(where: { $0.id == sectionID })
    }

    public func section(containing itemID: UUID) -> LayoutSection? {
        sections.first(where: { $0.rows.contains(where: { $0.items.contains(where: { $0.id == itemID }) }) })
    }

    public func section(containingRow rowID: UUID) -> LayoutSection? {
        sections.first(where: { $0.rows.contains(where: { $0.id == rowID }) })
    }

    public func row(containing itemID: UUID) -> LayoutRow? {
        sections.lazy.flatMap(\.rows).first(where: { $0.items.contains(where: { $0.id == itemID }) })
    }

    public func item(_ itemID: UUID) -> LayoutItem? {
        sections.lazy.flatMap(\.rows).flatMap(\.items).first(where: { $0.id == itemID })
    }

    public func canMove(_ itemID: UUID, to destination: Destination) -> Bool {
        guard item(itemID) != nil else { return false }
        switch destination {
        case .beside(let targetID, _):
            guard targetID != itemID, let moving = item(itemID), !moving.kind.requiresFullWidth,
                  let targetRow = row(containing: targetID) else { return false }
            let alreadyInRow = targetRow.items.contains(where: { $0.id == itemID })
            return alreadyInRow || !targetRow.isFull
        case .newRow(let rowID, _):
            guard let target = sections.lazy.flatMap(\.rows).first(where: { $0.id == rowID }) else { return false }
            return !(target.items.count == 1 && target.items[0].id == itemID)
        case .sectionStart(let sectionID), .sectionEnd(let sectionID):
            return section(sectionID) != nil
        }
    }

    public func canInsert(_ item: LayoutItem, at destination: Destination) -> Bool {
        switch destination {
        case .beside(let targetID, _):
            return !item.kind.requiresFullWidth && !(row(containing: targetID)?.isFull ?? true)
        case .newRow(let rowID, _):
            return section(containingRow: rowID) != nil
        case .sectionStart(let sectionID), .sectionEnd(let sectionID):
            return section(sectionID) != nil
        }
    }

    @discardableResult
    public mutating func move(_ itemID: UUID, to destination: Destination) -> Bool {
        guard canMove(itemID, to: destination), let moving = item(itemID) else { return false }
        var updated = self
        updated.detach(itemID)
        guard updated.insert(moving, at: destination) else { return false }
        updated.removeEmptyRows()
        self = updated
        return true
    }

    @discardableResult
    public mutating func insert(_ item: LayoutItem, at destination: Destination) -> Bool {
        for sectionIndex in sections.indices {
            switch destination {
            case .beside(let targetID, let side):
                guard !item.kind.requiresFullWidth else { return false }
                guard let rowIndex = sections[sectionIndex].rows.firstIndex(where: { $0.items.contains(where: { $0.id == targetID }) }) else { continue }
                guard !sections[sectionIndex].rows[rowIndex].isFull,
                      let itemIndex = sections[sectionIndex].rows[rowIndex].items.firstIndex(where: { $0.id == targetID }) else { return false }
                sections[sectionIndex].rows[rowIndex].items.insert(item, at: side == .leading ? itemIndex : itemIndex + 1)
                return true
            case .newRow(let rowID, let edge):
                guard let rowIndex = sections[sectionIndex].rows.firstIndex(where: { $0.id == rowID }) else { continue }
                sections[sectionIndex].rows.insert(LayoutRow(items: [item]), at: edge == .above ? rowIndex : rowIndex + 1)
                return true
            case .sectionStart(let sectionID):
                guard sections[sectionIndex].id == sectionID else { continue }
                sections[sectionIndex].rows.insert(LayoutRow(items: [item]), at: 0)
                return true
            case .sectionEnd(let sectionID):
                guard sections[sectionIndex].id == sectionID else { continue }
                sections[sectionIndex].rows.append(LayoutRow(items: [item]))
                return true
            }
        }
        return false
    }

    public mutating func remove(_ itemID: UUID) {
        detach(itemID)
        removeEmptyRows()
    }

    public mutating func update(_ itemID: UUID, _ change: (inout LayoutItem) -> Void) {
        for sectionIndex in sections.indices {
            for rowIndex in sections[sectionIndex].rows.indices {
                if let itemIndex = sections[sectionIndex].rows[rowIndex].items.firstIndex(where: { $0.id == itemID }) {
                    change(&sections[sectionIndex].rows[rowIndex].items[itemIndex])
                    return
                }
            }
        }
    }

    public mutating func appendSection(_ section: LayoutSection) {
        sections.append(section)
    }

    public mutating func removeSection(_ sectionID: UUID) {
        sections.removeAll(where: { $0.id == sectionID })
    }

    public mutating func updateSection(_ sectionID: UUID, _ change: (inout LayoutSection) -> Void) {
        guard let index = sections.firstIndex(where: { $0.id == sectionID }) else { return }
        change(&sections[index])
    }

    public mutating func setReading(_ code: String?, forSection sectionID: UUID) {
        guard let index = sections.firstIndex(where: { $0.id == sectionID }) else { return }
        let previous = sections[index].metricCode
        sections[index].metricCode = code
        guard let code, let previous, previous != code else { return }
        for rowIndex in sections[index].rows.indices {
            for itemIndex in sections[index].rows[rowIndex].items.indices where sections[index].rows[rowIndex].items[itemIndex].metricCode == previous {
                sections[index].rows[rowIndex].items[itemIndex].metricCode = code
            }
        }
    }

    public func canMoveSection(_ sectionID: UUID, to destination: SectionDestination) -> Bool {
        switch destination {
        case .before(let targetID), .after(let targetID):
            return targetID != sectionID && section(sectionID) != nil && section(targetID) != nil
        }
    }

    @discardableResult
    public mutating func moveSection(_ sectionID: UUID, to destination: SectionDestination) -> Bool {
        guard canMoveSection(sectionID, to: destination), let moving = section(sectionID) else { return false }
        sections.removeAll(where: { $0.id == sectionID })
        switch destination {
        case .before(let targetID):
            guard let index = sections.firstIndex(where: { $0.id == targetID }) else { return false }
            sections.insert(moving, at: index)
        case .after(let targetID):
            guard let index = sections.firstIndex(where: { $0.id == targetID }) else { return false }
            sections.insert(moving, at: index + 1)
        }
        return true
    }

    private mutating func detach(_ itemID: UUID) {
        for sectionIndex in sections.indices {
            for rowIndex in sections[sectionIndex].rows.indices {
                sections[sectionIndex].rows[rowIndex].items.removeAll(where: { $0.id == itemID })
            }
        }
    }

    private mutating func removeEmptyRows() {
        for sectionIndex in sections.indices {
            sections[sectionIndex].rows.removeAll(where: { $0.items.isEmpty })
        }
        sections.removeAll(where: { !$0.hasHeader && $0.rows.isEmpty })
    }
}

extension DashboardSettings {
    public var effectiveLayout: PageLayout {
        if let layout {
            return layout
        }
        var result = PageLayout.standard
        result.sections.append(contentsOf: Self.convertLegacy(displaySections))
        return result
    }

    static func convertLegacy(_ sections: [DashboardDisplaySection]) -> [LayoutSection] {
        sections.enumerated().map { sectionIndex, section in
            let sectionKey = sectionIndex + 1
            let code = section.metric.code
            let kind = MetricKind.kind(for: section.metric)
            let title = section.title == section.metric.name ? kind.displayName : section.title
            let icon = section.icon == "number" ? kind.symbol : section.icon

            let rows: [LayoutRow] = section.blocks.enumerated().compactMap { blockIndex, block in
                let blockKey = blockIndex + 1
                let items: [LayoutItem] = block.subblocks
                    .sorted(by: { $0.index < $1.index })
                    .prefix(LayoutRow.maximumItems)
                    .enumerated()
                    .map { position, subblock in
                        let id = PageLayout.stableID(item: sectionKey, blockKey, position)
                        switch subblock.type {
                        case .reading:
                            return LayoutItem(id: id, kind: .reading, metricCode: code)
                        case .graph:
                            return LayoutItem(id: id, kind: .graph, metricCode: code)
                        case .value:
                            return LayoutItem(id: id, kind: .value, metricCode: code,
                                              statistic: (subblock.configuration as? DashboardValueConfiguration)?.statistic)
                        }
                    }
                return items.isEmpty ? nil : LayoutRow(id: PageLayout.stableID(row: sectionKey, blockKey), items: items)
            }
            return LayoutSection(id: PageLayout.stableID(section: sectionKey), title: title, icon: icon, metricCode: code, rows: rows)
        }
    }
}
