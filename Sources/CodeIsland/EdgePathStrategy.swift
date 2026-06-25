import AppKit
import CodeIslandCore

/// Edge position options for the desktop pet
enum PetEdgePosition: String {
    case left = "left"
    case right = "right"
    case bottom = "bottom"
    case auto = "auto"
}

/// Configuration for pet window
struct PetWindowConfig {
    static let baseSize: CGFloat = 30   // Default pet size (16x12 sprite with padding)
    static let minSize: CGFloat = 15
    static let maxSize: CGFloat = 150
    static let edgeMargin: CGFloat = 10
}

/// Strategy for calculating pet movement paths along screen edges
struct EdgePathStrategy {
    /// Calculate initial position for pet on given screen and edge preference
    static func initialPosition(for screen: NSScreen, edge: PetEdgePosition) -> CGPoint {
        let margin = PetWindowConfig.edgeMargin
        let size = PetWindowConfig.baseSize
        let frame = screen.frame

        switch edge {
        case .left:
            return CGPoint(x: frame.minX + margin, y: frame.midY - size / 2)
        case .right:
            return CGPoint(x: frame.maxX - size - margin, y: frame.midY - size / 2)
        case .bottom:
            return CGPoint(x: frame.midX - size / 2, y: frame.minY + margin)
        case .auto:
            // Default to left edge for auto mode
            return CGPoint(x: frame.minX + margin, y: frame.midY - size / 2)
        }
    }

    /// Generate a path of points along the screen edges for pet movement
    /// Returns array of CGPoints representing the movement path
    static func edgePath(for screen: NSScreen, currentPos: CGPoint) -> [CGPoint] {
        let margin = PetWindowConfig.edgeMargin
        let frame = screen.frame
        var path: [CGPoint] = []

        // Generate points along left edge
        let leftTop = CGPoint(x: frame.minX + margin, y: frame.maxY - PetWindowConfig.baseSize - margin)
        let leftBottom = CGPoint(x: frame.minX + margin, y: frame.minY + margin)
        path.append(contentsOf: generateVerticalPath(from: leftBottom, to: leftTop))

        // Generate points along bottom edge
        let bottomRight = CGPoint(x: frame.maxX - PetWindowConfig.baseSize - margin, y: frame.minY + margin)
        path.append(contentsOf: generateHorizontalPath(from: leftBottom, to: bottomRight))

        // Generate points along right edge
        let rightTop = CGPoint(x: frame.maxX - PetWindowConfig.baseSize - margin, y: frame.maxY - PetWindowConfig.baseSize - margin)
        path.append(contentsOf: generateVerticalPath(from: bottomRight, to: rightTop))

        // Generate points along top edge back to start
        let topLeft = CGPoint(x: frame.minX + margin, y: frame.maxY - PetWindowConfig.baseSize - margin)
        path.append(contentsOf: generateHorizontalPath(from: rightTop, to: topLeft))

        return path
    }

    /// Find the nearest point on screen edges to a given point
    static func nearestEdgePoint(on screen: NSScreen, to point: CGPoint) -> CGPoint {
        let margin = PetWindowConfig.edgeMargin
        let frame = screen.frame

        // Get distances to each edge
        let distToLeft = abs(point.x - (frame.minX + margin))
        let distToRight = abs(point.x - (frame.maxX - PetWindowConfig.baseSize - margin))
        let distToTop = abs(point.y - (frame.maxY - PetWindowConfig.baseSize - margin))
        let distToBottom = abs(point.y - (frame.minY + margin))

        // Find minimum distance
        let minDist = min(distToLeft, distToRight, distToTop, distToBottom)

        // Snap to nearest edge
        if minDist == distToLeft {
            return CGPoint(
                x: frame.minX + margin,
                y: clamp(point.y, min: frame.minY + margin, max: frame.maxY - PetWindowConfig.baseSize - margin)
            )
        } else if minDist == distToRight {
            return CGPoint(
                x: frame.maxX - PetWindowConfig.baseSize - margin,
                y: clamp(point.y, min: frame.minY + margin, max: frame.maxY - PetWindowConfig.baseSize - margin)
            )
        } else if minDist == distToTop {
            return CGPoint(
                x: clamp(point.x, min: frame.minX + margin, max: frame.maxX - PetWindowConfig.baseSize - margin),
                y: frame.maxY - PetWindowConfig.baseSize - margin
            )
        } else {
            return CGPoint(
                x: clamp(point.x, min: frame.minX + margin, max: frame.maxX - PetWindowConfig.baseSize - margin),
                y: frame.minY + margin
            )
        }
    }

    /// Clamp a value between min and max
    private static func clamp(_ value: CGFloat, min: CGFloat, max: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, min), max)
    }

    /// Generate vertical path points
    private static func generateVerticalPath(from: CGPoint, to: CGPoint, step: CGFloat = 20) -> [CGPoint] {
        let distance = abs(to.y - from.y)
        let steps = Int(distance / step)
        var path: [CGPoint] = []

        for i in 0...steps {
            let pct = CGFloat(i) / CGFloat(steps)
            let y = from.y + (to.y - from.y) * pct
            path.append(CGPoint(x: from.x, y: y))
        }

        return path
    }

    /// Generate horizontal path points
    private static func generateHorizontalPath(from: CGPoint, to: CGPoint, step: CGFloat = 20) -> [CGPoint] {
        let distance = abs(to.x - from.x)
        let steps = Int(distance / step)
        var path: [CGPoint] = []

        for i in 0...steps {
            let pct = CGFloat(i) / CGFloat(steps)
            let x = from.x + (to.x - from.x) * pct
            path.append(CGPoint(x: x, y: from.y))
        }

        return path
    }

    /// Constrain point to screen edges
    static func clampToScreenEdges(_ point: CGPoint, on screen: NSScreen) -> CGPoint {
        let margin = PetWindowConfig.edgeMargin
        let frame = screen.frame

        return CGPoint(
            x: clamp(point.x, min: frame.minX + margin, max: frame.maxX - PetWindowConfig.baseSize - margin),
            y: clamp(point.y, min: frame.minY + margin, max: frame.maxY - PetWindowConfig.baseSize - margin)
        )
    }
}
