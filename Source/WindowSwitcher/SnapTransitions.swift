// Pure transition rules for Win + arrow gestures. WindowSnap.swift handles the event tap, macOS APIs and
// animation; this file specifies what a single physical arrow press means while Win remains held. A new
// Win press starts a new gesture even when the window is already tiled.
// When adding a sequence, check its mirror image, a release between keys, and restoration from a minimized
// window. Do not infer the gesture phase from an in-flight animation.

import CoreGraphics

// Use macOS virtual key codes so the gesture is independent of the current keyboard layout. Horizontal
// directions select a side; vertical directions change height, minimize or restore.
enum SnapDirection: UInt16 {
    case left = 123, right = 124, down = 125, up = 126

    // The transition table checks this before choosing a side. Vertical keys must never be passed
    // to half(), which expects Left or Right.
    var isHorizontal: Bool { self == .left || self == .right }
}

// Represent halves, quarters and the full usable work area. Maximized means filling the current display's
// work area, not entering a separate macOS full-screen Space.
enum SnapLayout: Equatable {
    case left, right, upperLeft, upperRight, lowerLeft, lowerRight, maximized

    // A quarter has both components, a half only a horizontal component, and maximized neither.
    // Returning nil avoids treating the maximized frame as a tile on an arbitrary side.
    var horizontal: SnapDirection? {
        switch self {
        case .left, .upperLeft, .lowerLeft: return .left
        case .right, .upperRight, .lowerRight: return .right
        case .maximized: return nil
        }
    }

    // Only quarters have a vertical component. This distinguishes a full-height half from an upper
    // or lower quarter when deciding whether Up should maximize or move through a half first.
    var vertical: SnapDirection? {
        switch self {
        case .upperLeft, .upperRight: return .up
        case .lowerLeft, .lowerRight: return .down
        default: return nil
        }
    }

    // Choose the left or right full-height layout. The caller must pass a horizontal direction; the
    // non-left branch is the right side.
    static func half(_ direction: SnapDirection) -> SnapLayout {
        direction == .left ? .left : .right
    }

    // Combine a horizontal side with an upper or lower position. Keeping these axes independent allows a
    // later key to change just one dimension.
    static func quarter(_ horizontal: SnapDirection, _ vertical: SnapDirection) -> SnapLayout {
        if horizontal == .left { return vertical == .up ? .upperLeft : .lowerLeft }
        return vertical == .up ? .upperRight : .lowerRight
    }

    // Split the supplied work area in Accessibility coordinates, where smaller Y is higher on screen.
    // Round the split down once and use the exact remaining extent for the opposite tile. This avoids gaps
    // or overlap on odd-sized displays and works with nonzero display origins.
    func frame(in area: CGRect) -> CGRect {
        let splitX = area.minX + floor(area.width / 2)
        let splitY = area.minY + floor(area.height / 2)
        var result = area
        if let horizontal {
            result.origin.x = horizontal == .left ? area.minX : splitX
            result.size.width = horizontal == .left ? splitX - area.minX : area.maxX - splitX
        }
        if let vertical {
            result.origin.y = vertical == .up ? area.minY : splitY
            result.size.height = vertical == .up ? splitY - area.minY : area.maxY - splitY
        }
        return result
    }

    // From a quarter, pressing the direction of the current side expands it to a full half. Crossing to
    // the opposite side preserves the upper or lower position. A half or maximized window moves directly
    // to the requested half.
    func movingHorizontally(_ direction: SnapDirection) -> SnapLayout {
        // A quarter expands to its full half on the same side. Crossing to
        // the opposite side preserves its upper/lower position.
        if let vertical, horizontal != direction { return .quarter(direction, vertical) }
        return .half(direction)
    }
}

// Track the gesture rather than only the current rectangle. firstUp and firstDown allow the next
// horizontal key to form a quarter. ascendingHalf distinguishes an upward transition from a lower quarter
// from an ordinary half, where Up would normally enter an upper quarter. restored preserves the layout of
// a window brought back from Dock.
enum SnapPhase: Equatable {
    case start
    case layout(SnapLayout)
    case ascendingHalf(SnapDirection)
    case firstUp
    case firstDown
    case minimized
    case restored(SnapLayout?)

    // Recover the intended layout before minimizing, including while a native animation is in flight.
    // Phases without an established layout must fall back to the last saved frame.
    var knownLayout: SnapLayout? {
        switch self {
        case .layout(let layout), .restored(.some(let layout)): return layout
        case .ascendingHalf(let side): return .half(side)
        case .firstUp: return .maximized
        default: return nil
        }
    }
}

// Describe the operation separately from the next phase. A no-op can advance the state without changing
// the window. restoreAndSnap is needed when Down temporarily minimizes a window and the next horizontal
// press targets a lower quarter.
enum SnapAction: Equatable {
    case none
    case snap(SnapLayout)
    case minimize
    case restore
    case restoreAndSnap(SnapLayout)
}

// Keep the visual action and the next phase together so the caller can commit state only after the
// operation succeeds. The pure transition helpers do not query macOS or mutate any window.
struct SnapTransition: Equatable {
    let action: SnapAction
    let next: SnapPhase

    // Return a layout action and the matching normal layout phase. Use a specialized phase instead if the
    // next key must depend on how the layout was reached.
    private static func snap(_ layout: SnapLayout) -> SnapTransition {
        SnapTransition(action: .snap(layout), next: .layout(layout))
    }

    // Return a restore action with the remembered layout, if available. A missing layout does not prevent
    // restoration of the stored frame.
    private static func restore(_ previous: SnapLayout?) -> SnapTransition {
        SnapTransition(action: .restore, next: .restored(previous))
    }

    // A lower quarter expands to its full-height half, then the next Up maximizes it. An upper quarter or
    // restored ordinary window maximizes directly. The intermediate phase prevents the second Up from
    // producing an unwanted upper quarter.
    private static func moveUp(from layout: SnapLayout?) -> SnapTransition {
        if let layout, layout.vertical == .down, let side = layout.horizontal {
            return SnapTransition(action: .snap(.half(side)), next: .ascendingHalf(side))
        }
        return snap(.maximized)
    }

    /// One physical arrow press while Command remains held. A new Command
    /// gesture starts from .start, regardless of the window's current size.
    // For a new gesture, Left/Right selects a half, Up restores the last eligible minimized window or
    // maximizes, and Down minimizes. With Win still held, Up then Right creates the upper-right quarter;
    // Down then Right restores into the lower-right quarter. A second Down after minimizing disables
    // horizontal moves until Up restores the window.
    // For an existing quarter, Down moves an upper quarter to the corresponding lower one and then
    // minimizes it. After restoration, a horizontal key can cross to the opposite quarter or expand the
    // current side. The executor supplies the saved layout and whether restoration is possible.
    static func decide(_ direction: SnapDirection, phase: SnapPhase,
                       canRestore: Bool, minimizedLayout: SnapLayout?) -> SnapTransition {
        switch phase {
        case .start:
            if direction.isHorizontal { return snap(.half(direction)) }
            if direction == .up {
                if canRestore { return restore(minimizedLayout) }
                return SnapTransition(action: .snap(.maximized), next: .firstUp)
            }
            return SnapTransition(action: .minimize, next: .firstDown)

        case .firstUp:
            if direction.isHorizontal { return snap(.quarter(direction, .up)) }
            if direction == .up { return SnapTransition(action: .none, next: .layout(.maximized)) }
            return SnapTransition(action: .minimize, next: .minimized)

        case .firstDown:
            if direction == .up { return restore(minimizedLayout) }
            if direction.isHorizontal {
                let quarter = SnapLayout.quarter(direction, .down)
                return SnapTransition(action: .restoreAndSnap(quarter), next: .layout(quarter))
            }
            return SnapTransition(action: .none, next: .minimized)

        case .minimized:
            if direction == .up { return restore(minimizedLayout) }
            return SnapTransition(action: .none, next: .minimized)

        case .restored(let layout):
            if direction.isHorizontal { return snap(layout?.movingHorizontally(direction) ?? .half(direction)) }
            if direction == .up { return moveUp(from: layout) }
            return SnapTransition(action: .minimize, next: .minimized)

        case .ascendingHalf(let side):
            if direction.isHorizontal { return snap(.half(direction)) }
            if direction == .up { return snap(.maximized) }
            return snap(.quarter(side, .down))

        case .layout(let layout):
            if direction.isHorizontal { return snap(layout.movingHorizontally(direction)) }
            if layout == .maximized {
                if direction == .up { return SnapTransition(action: .none, next: phase) }
                return SnapTransition(action: .minimize, next: .minimized)
            }
            if let horizontal = layout.horizontal, layout.vertical == nil {
                return snap(.quarter(horizontal, direction))
            }
            // Up from a lower quarter moves through the full-height half
            // before maximizing. Up from an upper quarter maximizes directly.
            // Down from an upper quarter moves to the lower one; Down from the
            // lower quarter minimizes.
            if direction == .up { return moveUp(from: layout) }
            if layout.vertical == .up, let horizontal = layout.horizontal {
                return snap(.quarter(horizontal, .down))
            }
            return SnapTransition(action: .minimize, next: .minimized)
        }
    }
}
