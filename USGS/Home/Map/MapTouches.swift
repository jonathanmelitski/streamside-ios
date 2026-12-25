//
//  MapTouches.swift
//  USGS
//

import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Notices fingers on the map without taking part in what they do. MapKit says when the map moved, but not who moved it.
final class TouchWatcher: UIGestureRecognizer {
    var onTouch: () -> Void = {}
    /// They're dragging, pinching or turning the map, not just tapping it.
    var onDrag: () -> Void = {}

    private(set) var lastTouch = Date.distantPast
    private var fingers = Set<UITouch>()
    private var start = CGPoint.zero
    private var hasDragged = false

    /// About how far a finger drifts during an ordinary tap.
    private static let tapDrift: CGFloat = 10

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        lastTouch = .now
        if fingers.isEmpty {
            start = touches.first?.location(in: view) ?? .zero
            hasDragged = false
            onTouch()
        }
        fingers.formUnion(touches)
        if fingers.count > 1 {
            drag()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        lastTouch = .now
        guard let point = touches.first?.location(in: view), hypot(point.x - start.x, point.y - start.y) > Self.tapDrift else { return }
        drag()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    override func reset() {
        super.reset()
        fingers = []
        hasDragged = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    private func drag() {
        guard !hasDragged else { return }
        hasDragged = true
        onDrag()
    }

    private func lift(_ touches: Set<UITouch>) {
        lastTouch = .now
        fingers.subtract(touches)
        if fingers.isEmpty {
            state = .failed
        }
    }
}
