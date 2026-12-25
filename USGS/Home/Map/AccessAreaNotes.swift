//
//  AccessAreaNotes.swift
//  USGS
//

import MapKit
import SwiftUI

/// Access areas the state has a note about, such as needing a permit.
final class NotedAreas: MKMultiPolygon {}

/// Orange and indigo stripes, so these stand out from other access areas without relying on color alone.
final class StripedAreasRenderer: MKOverlayRenderer {
    private let shapes: [CGPath]
    private let base: CGColor
    private let stripe: CGColor
    private let border: CGColor

    /// In points on screen.
    private static let stripeWidth: CGFloat = 5
    private static let borderWidth: CGFloat = 1.5

    init(areas: NotedAreas) {
        let color = UIColor(MapLayer.color)
        base = color.withAlphaComponent(0.3).cgColor
        stripe = UIColor.systemOrange.withAlphaComponent(0.8).cgColor
        border = color.cgColor
        // The same as this renderer's own coordinates, which start at the corner of what it draws.
        let origin = areas.boundingMapRect.origin
        shapes = areas.polygons.map { polygon in
            let path = CGMutablePath()
            for ring in [polygon] + (polygon.interiorPolygons ?? []) where ring.pointCount > 2 {
                let points = UnsafeBufferPointer(start: ring.points(), count: ring.pointCount)
                path.addLines(between: points.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) })
                path.closeSubpath()
            }
            return path
        }
        super.init(overlay: areas)
    }

    /// MapKit calls this in the background, one tile at a time.
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let tile = rect(for: mapRect)
        let width = Self.stripeWidth / zoomScale
        let borderWidth = Self.borderWidth / zoomScale
        let visible = shapes.filter { $0.boundingBoxOfPath.insetBy(dx: -borderWidth, dy: -borderWidth).intersects(tile) }
        guard !visible.isEmpty else { return }

        // Counted from the same place in every tile, so stripes line up across them.
        let stripes = CGMutablePath()
        let period = width * 2
        var start = ((tile.minX + tile.minY) / period).rounded(.down) * period
        while start < tile.maxX + tile.maxY {
            stripes.addLines(between: [
                CGPoint(x: start - tile.minY, y: tile.minY),
                CGPoint(x: start + width - tile.minY, y: tile.minY),
                CGPoint(x: start + width - tile.maxY, y: tile.maxY),
                CGPoint(x: start - tile.maxY, y: tile.maxY),
            ])
            stripes.closeSubpath()
            start += period
        }

        for shape in visible {
            context.saveGState()
            context.addPath(shape)
            context.clip(using: .evenOdd)
            context.setFillColor(base)
            context.fill(tile)
            context.setFillColor(stripe)
            context.addPath(stripes)
            context.fillPath()
            context.restoreGState()

            context.addPath(shape)
            context.setStrokeColor(border)
            context.setLineWidth(borderWidth)
            context.setLineJoin(.round)
            context.strokePath()
        }
    }
}

extension MKPolygon {
    /// How far a point is from the shape, in map points. Zero inside it.
    func distance(from point: MKMapPoint) -> Double {
        let corners = UnsafeBufferPointer(start: points(), count: pointCount)
        guard var previous = corners.last else { return .infinity }
        var isInside = false
        var nearest = Double.infinity
        for corner in corners {
            if (corner.y > point.y) != (previous.y > point.y),
               point.x < (previous.x - corner.x) * (point.y - corner.y) / (previous.y - corner.y) + corner.x {
                isInside.toggle()
            }
            let dx = corner.x - previous.x
            let dy = corner.y - previous.y
            let length = dx * dx + dy * dy
            let along = length == 0 ? 0 : min(1, max(0, ((point.x - previous.x) * dx + (point.y - previous.y) * dy) / length))
            nearest = min(nearest, hypot(point.x - previous.x - along * dx, point.y - previous.y - along * dy))
            previous = corner
        }
        return isInside ? 0 : nearest
    }
}

/// An area's note, shown where it was tapped.
final class AreaNote: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let text: String
    let area: MKPolygon
    var hasAppeared = false

    init(coordinate: CLLocationCoordinate2D, text: String, area: MKPolygon) {
        self.coordinate = coordinate
        self.text = text
        self.area = area
    }
}

final class AreaNoteView: MKAnnotationView {
    private let label = UILabel()
    private let stack: UIStackView

    private static let maxWidth: CGFloat = 260
    private static let padding: CGFloat = 12
    /// Keeps it clear of the finger, and off the edges of the screen.
    private static let gap: CGFloat = 16

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        let symbol = UIImageView(image: UIImage(systemName: "exclamationmark.triangle.fill"))
        symbol.tintColor = .systemOrange
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline)
        symbol.setContentHuggingPriority(.required, for: .horizontal)
        symbol.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.numberOfLines = 0
        stack = UIStackView(arrangedSubviews: [symbol, label])
        stack.spacing = 8
        stack.alignment = .firstBaseline
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        backgroundColor = .systemBackground
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
        displayPriority = .required
        zPriority = .max
        canShowCallout = false
        addSubview(stack)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) isn't used")
    }

    /// Goes above the finger, or below when there's no room, and stays inside `area`.
    func show(_ text: String, at point: CGPoint, in area: CGRect) {
        label.text = text
        let symbolWidth = stack.arrangedSubviews[0].intrinsicContentSize.width + stack.spacing
        let limit = min(Self.maxWidth, area.width - Self.gap * 2) - Self.padding * 2 - symbolWidth
        let textSize = label.sizeThatFits(CGSize(width: limit, height: .greatestFiniteMagnitude))
        let size = CGSize(width: ceil(min(limit, textSize.width)) + symbolWidth + Self.padding * 2,
                          height: ceil(textSize.height) + Self.padding * 2)
        bounds = CGRect(origin: .zero, size: size)
        stack.frame = bounds.insetBy(dx: Self.padding, dy: Self.padding)

        let lowest = area.minX + Self.gap + size.width / 2
        let highest = max(lowest, area.maxX - Self.gap - size.width / 2)
        let offset = size.height / 2 + Self.gap
        let fitsAbove = point.y - offset - size.height / 2 > area.minY
        centerOffset = CGPoint(x: min(highest, max(lowest, point.x)) - point.x, y: fitsAbove ? -offset : offset)
        isAccessibilityElement = true
        accessibilityLabel = text
    }
}

#Preview("Note") {
    let view = AreaNoteView(annotation: nil, reuseIdentifier: nil)
    view.show("A NYC Environmental Protection access permit may be required", at: CGPoint(x: 200, y: 300),
              in: CGRect(x: 0, y: 0, width: 390, height: 600))
    return view
}
