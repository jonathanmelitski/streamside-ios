//
//  MapPins.swift
//  USGS
//

import SwiftUI
import MapKit
import USGSShared

/// Something on the map that opens when it's tapped.
enum MapItem: Hashable {
    case gage(String)
    case parking(String)
}

/// What a pin should be right now.
struct PinSpec {
    enum ID: Hashable {
        /// A gage with a full marker: saved, or open.
        case gage(String)
        /// Any other gage.
        case dot(String)
        case parking(String)
    }

    enum Look: Equatable {
        case gage(symbol: String, color: Color, condition: String?, showsLabel: Bool)
        case dot
        case parking
    }

    let id: ID
    let coordinate: CLLocationCoordinate2D
    let title: String
    let look: Look
}

/// A pin that stays the same object for as long as it's on the map, and changes in place.
final class Pin: NSObject, MKAnnotation {
    let id: PinSpec.ID
    @objc dynamic var coordinate: CLLocationCoordinate2D
    @objc dynamic var title: String?
    private(set) var look: PinSpec.Look
    /// MapKit recycles views that scroll out of sight. Only a pin's first appearance is worth animating.
    var hasAppeared = false

    init(_ spec: PinSpec) {
        id = spec.id
        coordinate = spec.coordinate
        title = spec.title
        look = spec.look
    }

    var item: MapItem {
        switch id {
        case .gage(let id), .dot(let id): .gage(id)
        case .parking(let id): .parking(id)
        }
    }

    /// Returns whether its view needs to change.
    func update(_ spec: PinSpec) -> Bool {
        if coordinate.latitude != spec.coordinate.latitude || coordinate.longitude != spec.coordinate.longitude {
            coordinate = spec.coordinate
        }
        guard title != spec.title || look != spec.look else { return false }
        title = spec.title
        look = spec.look
        return true
    }
}

/// A picture that can be tapped anywhere in a finger-sized area, and grows while it's open.
final class PicturePinView: MKAnnotationView {
    private static let touchSize: CGFloat = 44
    private static let openScale: CGFloat = 1.5

    private let picture = UIImageView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: Self.touchSize, height: Self.touchSize)
        backgroundColor = .clear
        clipsToBounds = false
        picture.contentMode = .center
        addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) isn't used")
    }

    func show(_ image: UIImage?) {
        picture.image = image
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = picture.image?.size ?? .zero
        // Bounds and center, since the frame means nothing while it's scaled.
        picture.bounds = CGRect(origin: .zero, size: size)
        picture.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        let transform = selected ? CGAffineTransform(scaleX: Self.openScale, y: Self.openScale) : .identity
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            picture.transform = transform
            return
        }
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.picture.transform = transform
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        picture.transform = .identity
        alpha = 1
    }
}

/// Draws the app's own SwiftUI icons once each, for pins to share.
@MainActor
final class PinPictures {
    private var pictures: [String: UIImage] = [:]

    func removeAll() {
        pictures = [:]
    }

    func dot(_ traits: UITraitCollection) -> UIImage? {
        picture("dot", traits) { CatalogDot() }
    }

    func parking(_ traits: UITraitCollection) -> UIImage? {
        picture("parking", traits) { ParkingIcon() }
    }

    private func picture(_ key: String, _ traits: UITraitCollection, @ViewBuilder content: () -> some View) -> UIImage? {
        if let picture = pictures[key] {
            return picture
        }
        let renderer = ImageRenderer(content: content()
            // Room for the shadow.
            .padding(4)
            .environment(\.colorScheme, traits.userInterfaceStyle == .dark ? .dark : .light))
        // Sharp even while it's grown.
        renderer.scale = max(1, traits.displayScale) * 1.5
        let picture = renderer.uiImage
        pictures[key] = picture
        return picture
    }
}

struct CatalogDot: View {
    var body: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}

struct ParkingIcon: View {
    var body: some View {
        Image(systemName: "parkingsign")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(MapLayer.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}

#Preview("Pins") {
    HStack(spacing: 24) {
        CatalogDot()
        ParkingIcon()
    }
    .padding()
}
