import CoreGraphics
import Foundation
import Combine

struct BoardPiece: Identifiable, Codable, Equatable {
    var id: String
    var frame: CGRect
    var rotation: CGFloat = 0
    var cutout = false

    init(id:String, frame:CGRect, rotation:CGFloat = 0, cutout:Bool = false) {
        self.id = id
        self.frame = frame
        self.rotation = rotation
        self.cutout = cutout
    }

    init(from decoder:Decoder) throws {
        let fields = try decoder.container(keyedBy:CodingKeys.self)
        id = try fields.decode(String.self,forKey:.id)
        frame = try fields.decode(CGRect.self,forKey:.frame)
        rotation = try fields.decodeIfPresent(CGFloat.self,forKey:.rotation) ?? 0
        cutout = try fields.decodeIfPresent(Bool.self,forKey:.cutout) ?? false
    }
}

// The same coordinates drive the narrow sidebar, expanded view, and PNG.
struct BoardLayout: Codable, Equatable {
    static let width: CGFloat = 1000
    static let margin: CGFloat = 24
    static let gap: CGFloat = 12
    var pieces: [BoardPiece] = []
    var manual = false

    var size: CGSize {
        let bottom = pieces.map { $0.visualBounds.maxY }.max() ?? 0
        return CGSize(width: Self.width, height: max(1000, ceil(bottom + Self.margin)))
    }

    mutating func add(_ clips: [Clip]) {
        var ids = Set(pieces.map(\.id))
        let incoming = clips.filter { ids.insert($0.id).inserted }
        guard !incoming.isEmpty else { return }
        var bottom = pieces.map { $0.visualBounds.maxY }.max() ?? 0
        for clip in incoming {
            let dims = clip.size.components(separatedBy:" × ").compactMap { Double($0) }
            let aspect = dims.count == 2 && dims.allSatisfy({ $0.isFinite && $0 > 0 }) ? dims[0]/dims[1] : 1
            let w = min(460, 680 * aspect)
            let frame = CGRect(x: Self.margin, y: bottom + Self.gap, width: w, height: w/aspect)
            pieces.append(BoardPiece(id: clip.id, frame: frame))
            bottom = frame.maxY
        }
        // Once edited, append below the composition without displacing anything.
        if !manual { arrange() }
    }

    mutating func arrange() {
        manual = false
        let columns: Int
        switch pieces.count {
        case 0...1: columns = 1
        case 2...6: columns = 2
        case 7...15: columns = 3
        case 16...30: columns = 4
        default: columns = min(16, Int(ceil(sqrt(Double(pieces.count)/1.6))))
        }
        let stride = (Self.width - 2 * Self.margin + Self.gap) / CGFloat(columns)
        var tops = Array(repeating: Self.margin, count: columns)
        for i in pieces.indices {
            let column = tops.indices.min { tops[$0] < tops[$1] }!
            let f = pieces[i].frame, visual = pieces[i].visualBounds
            let factor = min((stride - Self.gap)/visual.width, 940/visual.height)
            let centerX = Self.margin + CGFloat(column)*stride + (stride - Self.gap)/2
            let centerY = tops[column] + visual.height*factor/2
            pieces[i].frame = CGRect(x:centerX-f.width*factor/2, y:centerY-f.height*factor/2,
                                     width:f.width*factor, height:f.height*factor)
            tops[column] += visual.height*factor + Self.gap
        }
    }

}

final class ReferenceBoard: ObservableObject {
    @Published private(set) var layout: BoardLayout
    @Published var isOpen: Bool {
        didSet { defaults.set(isOpen,forKey:"referenceCanvas.open") }
    }
    @Published var expanded = false
    @Published private(set) var scrollTo: String?
    private let defaults: UserDefaults
    private let key = "referenceCanvas.v1"
    private var history: [BoardLayout] = []
    private var future: [BoardLayout] = []
    var canRedo: Bool { !future.isEmpty }
    var canUndo: Bool { !history.isEmpty }
    var ids: Set<String> { Set(layout.pieces.map(\.id)) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let restored = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(BoardLayout.self, from:$0) } ?? BoardLayout()
        layout = restored
        isOpen = defaults.object(forKey:"referenceCanvas.open") as? Bool ?? !restored.pieces.isEmpty
    }

    private func commit(_ next: BoardLayout, remember: Bool = true) {
        guard layout != next else { return }
        if remember {
            future.removeAll()
            if history.count == 20 { history.removeFirst() }
            history.append(layout)
        }
        layout = next
        if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey:key) }
    }

    func undo() {
        if let last = history.popLast() {
            future.append(layout)
            commit(last,remember:false)
        }
    }
    func redo() {
        if let next = future.popLast() {
            history.append(layout)
            commit(next,remember:false)
        }
    }
    func collect(_ clips: [Clip]) {
        var next = layout
        next.add(clips)
        let changed = next != layout
        commit(next)
        isOpen = true
        scrollTo = changed ? next.pieces.last?.id : clips.first?.id
    }
    func close() { expanded = false; isOpen = false }
    func arrange() {
        var next = layout
        next.arrange()
        commit(next)
        scrollTo = next.pieces.first?.id
    }
    func clear() { commit(BoardLayout()); scrollTo = nil }
    func remove(_ ids: Set<String>) {
        var next = layout
        next.pieces.removeAll { ids.contains($0.id) }
        if next.pieces.isEmpty || !next.manual { next.arrange() }
        commit(next)
    }

    // One group edit creates a single undo step. Keep the existing layer order
    // until the user explicitly raises or lowers the selection.
    func transform(_ pieces: [BoardPiece]) {
        let byID = Dictionary(uniqueKeysWithValues:pieces.map { ($0.id,$0) })
        var next = layout
        next.pieces = next.pieces.map { byID[$0.id] ?? $0 }
        guard next.pieces != layout.pieces else { return }
        next.manual = true
        commit(next)
    }
    func setCutout(_ ids:Set<String>, enabled:Bool) {
        var next = layout
        for i in next.pieces.indices where ids.contains(next.pieces[i].id) {
            next.pieces[i].cutout = enabled
        }
        commit(next)
    }
    func rotate(_ ids:Set<String>, by angle:CGFloat) {
        transform(BoardTransform.rotated(layout.pieces.filter { ids.contains($0.id) }, by:angle))
    }
    func resetRotation(_ ids:Set<String>) {
        let reset = layout.pieces.filter { ids.contains($0.id) && $0.rotation != 0 }.flatMap {
            BoardTransform.rotated([$0], by:-$0.rotation)
        }
        transform(reset)
    }
    func layer(_ ids: Set<String>, front: Bool) {
        var next = layout
        let group = next.pieces.filter { ids.contains($0.id) }
        let rest = next.pieces.filter { !ids.contains($0.id) }
        next.pieces = front ? rest + group : group + rest
        guard next.pieces != layout.pieces else { return }
        next.manual = true
        commit(next)
    }
    func reconcile(_ available: Set<String>,replacements:[String:String]=[:]) {
        // A permanent library removal must not be undoable from the canvas.
        func prune(_ current: BoardLayout) -> BoardLayout {
            var next = current
            var seen=Set<String>()
            next.pieces = current.pieces.compactMap { piece in
                var remapped=piece
                remapped.id=replacements[piece.id] ?? piece.id
                return available.contains(remapped.id) && seen.insert(remapped.id).inserted ? remapped:nil
            }
            if next.pieces.count != current.pieces.count && (!next.manual || next.pieces.isEmpty) { next.arrange() }
            return next
        }
        history = history.map(prune)
        future = future.map(prune)
        commit(prune(layout), remember:false)
    }
}
