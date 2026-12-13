import CoreGraphics
import Foundation

/// Keep canvas interaction local. Only commit a drag once, on mouse-up.
struct BoardInteraction {
    enum Operation {
        case move, scale(BoardCorner), rotate, marquee(Set<String>)
    }
    var selection = Set<String>()
    var marquee: CGRect?
    var preview = [String: BoardPiece]()
    private(set) var rotationDelta: CGFloat = 0
    var isRotating: Bool {
        if case .rotate = operation { return true }
        return false
    }
    private var source = [BoardPiece]()
    private var start = CGPoint.zero
    private var operation: Operation?
    private var solo: String?
    private var before = Set<String>()

    func display(_ piece: BoardPiece) -> BoardPiece {
        preview[piece.id] ?? piece
    }
    func selected(_ pieces:[BoardPiece]) -> [BoardPiece] {
        pieces.filter { selection.contains($0.id) }.map(display)
    }
    func handle(at p:CGPoint, in pieces:[BoardPiece], radius:CGFloat) -> BoardCorner? {
        let group = selected(pieces)
        guard !group.isEmpty else { return nil }
        let box = group.count == 1 ? group[0].frame : BoardTransform.bounds(group)
        let limit = min(radius, max(3, min(box.width,box.height)*0.33))
        return BoardCorner.allCases.first {
            let corner = BoardTransform.corner($0,of:group)
            return abs(p.x-corner.x) <= limit && abs(p.y-corner.y) <= limit
        }
    }
    mutating func begin(_ p:CGPoint, pieces:[BoardPiece], radius:CGFloat, additive:Bool, rotating:Bool = false) {
        before = selection
        start = p
        solo = nil
        operation = nil
        preview.removeAll()
        marquee = nil
        rotationDelta = 0
        if rotating && !selection.isEmpty {
            operation = .rotate
        } else if let corner = handle(at:p,in:pieces,radius:radius) {
            operation = .scale(corner)
        } else if let hit = pieces.last(where: { $0.contains(p) }) {
            if additive && selection.contains(hit.id) {
                selection.remove(hit.id)
            } else {
                if additive { selection.insert(hit.id) }
                else if selection.contains(hit.id) { solo = hit.id }
                else { selection = [hit.id] }
                operation = .move
            }
        } else {
            if !additive { selection.removeAll() }
            operation = .marquee(selection)
        }
        source = selected(pieces)
    }
    mutating func track(_ p:CGPoint, pieces:[BoardPiece], snap:Bool = false) {
        let delta = CGSize(width:p.x-start.x,height:p.y-start.y)
        let changed: [BoardPiece]
        solo = nil
        switch operation {
        case .move: changed = BoardTransform.move(source,by:delta)
        case .scale(let corner): changed = BoardTransform.scale(source,from:corner,by:delta)
        case .rotate:
            let box = BoardTransform.bounds(source)
            let x = p.x-box.midX, y = p.y-box.midY
            guard x != 0 || y != 0 else { return }
            var angle = atan2(y,x) - atan2(start.y-box.midY,start.x-box.midX)
            if snap {
                let step = CGFloat.pi / 12
                let initial = source.count == 1 ? source[0].rotation : 0
                angle = ((initial + angle) / step).rounded() * step - initial
            }
            rotationDelta = BoardTransform.normalized(angle)
            changed = BoardTransform.rotated(source,by:rotationDelta)
        case .marquee(let original):
            let box = CGRect(origin:start,size:delta).standardized
            marquee = box
            selection = original.union(pieces.filter { $0.intersects(box) }.map(\.id))
            return
        case nil: return
        }
        preview = Dictionary(uniqueKeysWithValues:changed.map { ($0.id,$0) })
    }
    mutating func finish(cancel:Bool = false) -> [BoardPiece] {
        if cancel { selection = before }
        else if let solo { selection = [solo] }
        let changed = cancel || preview.isEmpty ? [] : source.map(display)
        preview.removeAll()
        marquee = nil
        operation = nil
        rotationDelta = 0
        solo = nil
        source.removeAll()
        return changed
    }
}
