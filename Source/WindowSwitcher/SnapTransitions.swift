import CoreGraphics

enum SnapDirection: UInt16 {
    case left = 123, right = 124, down = 125, up = 126

    var isHorizontal: Bool { self == .left || self == .right }
}

enum SnapLayout: Equatable {
    case left, right, upperLeft, upperRight, lowerLeft, lowerRight, maximized

    var horizontal: SnapDirection? {
        switch self {
        case .left, .upperLeft, .lowerLeft: return .left
        case .right, .upperRight, .lowerRight: return .right
        case .maximized: return nil
        }
    }

    var vertical: SnapDirection? {
        switch self {
        case .upperLeft, .upperRight: return .up
        case .lowerLeft, .lowerRight: return .down
        default: return nil
        }
    }

    static func half(_ direction: SnapDirection) -> SnapLayout {
        direction == .left ? .left : .right
    }

    static func quarter(_ horizontal: SnapDirection, _ vertical: SnapDirection) -> SnapLayout {
        if horizontal == .left { return vertical == .up ? .upperLeft : .lowerLeft }
        return vertical == .up ? .upperRight : .lowerRight
    }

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

    func movingHorizontally(_ direction: SnapDirection) -> SnapLayout {
        // A quarter expands to its full half on the same side. Crossing to
        // the opposite side preserves its upper/lower position.
        if let vertical, horizontal != direction { return .quarter(direction, vertical) }
        return .half(direction)
    }
}

enum SnapPhase: Equatable {
    case start
    case layout(SnapLayout)
    case ascendingHalf(SnapDirection)
    case firstUp
    case firstDown
    case minimized
    case restored(SnapLayout?)

    var knownLayout: SnapLayout? {
        switch self {
        case .layout(let layout), .restored(.some(let layout)): return layout
        case .ascendingHalf(let side): return .half(side)
        case .firstUp: return .maximized
        default: return nil
        }
    }
}

enum SnapAction: Equatable {
    case none
    case snap(SnapLayout)
    case minimize
    case restore
    case restoreAndSnap(SnapLayout)
}

struct SnapTransition: Equatable {
    let action: SnapAction
    let next: SnapPhase

    private static func snap(_ layout: SnapLayout) -> SnapTransition {
        SnapTransition(action: .snap(layout), next: .layout(layout))
    }

    private static func restore(_ previous: SnapLayout?) -> SnapTransition {
        SnapTransition(action: .restore, next: .restored(previous))
    }

    private static func moveUp(from layout: SnapLayout?) -> SnapTransition {
        if let layout, layout.vertical == .down, let side = layout.horizontal {
            return SnapTransition(action: .snap(.half(side)), next: .ascendingHalf(side))
        }
        return snap(.maximized)
    }

    /// One physical arrow press while Command remains held. A new Command
    /// gesture starts from .start, regardless of the window's current size.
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
