//
//  GraphGestures.swift
//  USGS
//

import SwiftUI
import UIKit

/// The graph sits in a page that scrolls, in a sheet that drags. UIKit recognizers are used because they can decline a
/// vertical swipe before it starts, which leaves it to the page and the sheet.
@MainActor
final class GraphGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    static let name = "graph"

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: pan.view)
        return abs(velocity.x) > abs(velocity.y)
    }

    /// A second finger can land at any point and start a pinch.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        recognizer.name == Self.name && other.name == Self.name
            && (recognizer is UIPinchGestureRecognizer || other is UIPinchGestureRecognizer)
    }

    /// The page and sheet wait to hear whether a swipe is horizontal.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        recognizer is UIPanGestureRecognizer && other is UIPanGestureRecognizer && other.name != Self.name
    }
}

/// A one-finger horizontal drag.
struct GraphPanGesture: UIGestureRecognizerRepresentable {
    enum Phase {
        /// The finger's position, and how far it moved since the last change.
        case changed(x: CGFloat, change: CGFloat)
        case ended(velocity: CGFloat)
    }

    let action: (Phase) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> GraphGestureDelegate {
        GraphGestureDelegate()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.name = GraphGestureDelegate.name
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            let change = recognizer.translation(in: recognizer.view).x
            recognizer.setTranslation(.zero, in: recognizer.view)
            action(.changed(x: context.converter.localLocation.x, change: change))
        case .ended:
            action(.ended(velocity: recognizer.velocity(in: recognizer.view).x))
        case .cancelled, .failed:
            action(.ended(velocity: 0))
        default:
            break
        }
    }
}

struct GraphPinchGesture: UIGestureRecognizerRepresentable {
    enum Phase {
        case began(x: CGFloat)
        /// The scale is relative to the start of the pinch.
        case changed(x: CGFloat, scale: CGFloat)
        case ended
    }

    let action: (Phase) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> GraphGestureDelegate {
        GraphGestureDelegate()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.name = GraphGestureDelegate.name
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        let x = context.converter.localLocation.x
        switch recognizer.state {
        case .began:
            action(.began(x: x))
        case .changed:
            // With one finger lifted, the center jumps to the finger that's left.
            guard recognizer.numberOfTouches >= 2 else { return }
            action(.changed(x: x, scale: recognizer.scale))
        case .ended, .cancelled, .failed:
            action(.ended)
        default:
            break
        }
    }
}

/// Touch and hold, then drag.
struct GraphHoldGesture: UIGestureRecognizerRepresentable {
    /// The finger's position, or nil once it lifts.
    let action: (CGFloat?) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> GraphGestureDelegate {
        GraphGestureDelegate()
    }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.name = GraphGestureDelegate.name
        recognizer.minimumPressDuration = 0.2
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            action(context.converter.localLocation.x)
        case .ended, .cancelled, .failed:
            action(nil)
        default:
            break
        }
    }
}
