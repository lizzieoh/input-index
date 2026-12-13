import CoreGraphics
import Foundation

private extension CGRect {
    var centerPoint: CGPoint { CGPoint(x: midX, y: midY) }

    func spin(_ angle: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: midX, y: midY)
            .rotated(by: angle).translatedBy(x: -midX, y: -midY)
    }
}

extension BoardPiece {
    var visualBounds: CGRect { rotation == 0 ? frame : frame.applying(frame.spin(rotation)) }

    func contains(_ p: CGPoint) -> Bool {
        frame.contains(rotation == 0 ? p : p.applying(frame.spin(-rotation)))
    }

    func intersects(_ box: CGRect) -> Bool {
        // Test both rectangles' axes so dragging through an empty corner misses.
        visualBounds.intersects(box) &&
            (rotation == 0 || frame.intersects(box.applying(frame.spin(-rotation))))
    }
}

enum BoardCorner: CaseIterable, Hashable {
    case topLeft, topRight, bottomLeft, bottomRight

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft:     return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight:    return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft:  return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }
}

enum BoardTransform {
    static func bounds(_ pieces: [BoardPiece]) -> CGRect {
        guard !pieces.isEmpty else { return .zero }
        return pieces.reduce(CGRect.null) { $0.union($1.visualBounds) }
    }

    static func corner(_ corner: BoardCorner, of pieces: [BoardPiece]) -> CGPoint {
        guard pieces.count == 1, let piece = pieces.first else { return corner.point(in: bounds(pieces)) }
        let p = corner.point(in: piece.frame)
        return piece.rotation == 0 ? p : p.applying(piece.frame.spin(piece.rotation))
    }

    // Constrain the entire selection before moving its members to preserve spacing.
    static func move(_ pieces: [BoardPiece], by delta: CGSize) -> [BoardPiece] {
        let box = bounds(pieces)
        let dx = max(-box.minX, min(BoardLayout.width - box.maxX, delta.width))
        let dy = max(-box.minY, delta.height)
        guard dx != 0 || dy != 0 else { return pieces }
        return pieces.map { piece in
            var result = piece
            result.frame = piece.frame.offsetBy(dx: dx, dy: dy)
            return result
        }
    }

    private static func scaled(_ pieces: [BoardPiece], around anchor: CGPoint, factor: CGFloat) -> [BoardPiece] {
        pieces.map { piece in
            let rect = piece.frame
            var result = piece
            result.frame = CGRect(x: anchor.x + (rect.minX - anchor.x) * factor,
                                  y: anchor.y + (rect.minY - anchor.y) * factor,
                                  width: rect.width * factor, height: rect.height * factor)
            return result
        }
    }

    static func scale(_ pieces: [BoardPiece], from corner: BoardCorner, by delta: CGSize) -> [BoardPiece] {
        let box = bounds(pieces)
        guard box.width > 0, box.height > 0 else { return pieces }
        let handle = Self.corner(corner, of: pieces)
        let anchor = CGPoint(x: 2 * box.midX - handle.x, y: 2 * box.midY - handle.y)
        let dx = handle.x - anchor.x
        let dy = handle.y - anchor.y
        // Project onto the handle diagonal so the same scale applies to sizes and gaps.
        let proposed = 1 + (delta.width * dx + delta.height * dy) / (dx * dx + dy * dy)
        // A rotated corner can lie between both horizontal extremes. Check each edge.
        let left = anchor.x - box.minX, right = box.maxX - anchor.x, top = anchor.y - box.minY
        let horizontalLimit = min(left > 1e-9 ? anchor.x / left : .infinity,
                                  right > 1e-9 ? (BoardLayout.width - anchor.x) / right : .infinity)
        let verticalLimit = top > 1e-9 ? anchor.y / top : .infinity
        let minimum = min(1, 48 / max(box.width, box.height))
        let factor = min(horizontalLimit, verticalLimit, max(minimum, proposed))
        guard factor > 0, factor.isFinite, factor != 1 else { return pieces }

        return move(scaled(pieces, around: anchor, factor: factor), by: .zero)
    }

    static func normalized(_ angle: CGFloat) -> CGFloat {
        let radians = angle.remainder(dividingBy: 2 * .pi)
        if abs(radians) < 1e-12 { return 0 }
        return radians == -.pi ? .pi : radians
    }

    static func rotated(_ pieces: [BoardPiece], by angle: CGFloat) -> [BoardPiece] {
        guard !pieces.isEmpty, angle.isFinite, normalized(angle) != 0 else { return pieces }
        let transform = bounds(pieces).spin(angle)
        var turned = pieces.map { piece in
            var result = piece
            result.rotation = normalized(piece.rotation + angle)
            if pieces.count > 1 {
                let center = piece.frame.centerPoint
                let target = center.applying(transform)
                result.frame = piece.frame.offsetBy(dx: target.x - center.x, dy: target.y - center.y)
            }
            return result
        }
        // Only shrink when translation alone cannot fit the new width.
        let box = bounds(turned)
        if box.width > BoardLayout.width {
            turned = scaled(turned, around: box.centerPoint, factor: BoardLayout.width / box.width)
        }
        return move(turned, by: .zero)
    }
}
