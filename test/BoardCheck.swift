import CoreGraphics
import Foundation

struct Clip { let id: String; let size: String }
@main struct BoardCheck {
    static func main() {
        let key = UUID().uuidString
        let defaults = UserDefaults(suiteName:key)!
        defer { defaults.removePersistentDomain(forName:key) }
        // Saved boards from before rotation and cutouts must decode unchanged.
        defaults.set(Data(#"{"manual":true,"pieces":[{"id":"portrait","frame":[[20,30],[150,230]]}]}"#.utf8),
                     forKey:"referenceCanvas.v1")
        let board = ReferenceBoard(defaults:defaults)
        precondition(board.layout.manual && board.layout.pieces == [
            BoardPiece(id:"portrait",frame:CGRect(x:20,y:30,width:150,height:230))
        ])
        board.rotate(["portrait"],by:.pi/4)
        let rotated = board.layout
        board.setCutout(["portrait"],enabled:true)
        precondition(ReferenceBoard(defaults:defaults).layout == board.layout)
        board.undo()
        precondition(board.layout == rotated)
        board.redo()
        board.collect([Clip(id:"B",size:"640 × 480")])
        board.arrange()
        let pair = board.layout.pieces
        precondition(pair[0].cutout && pair[0].rotation == .pi/4)
        precondition(!pair[0].visualBounds.intersects(pair[1].visualBounds))
        board.resetRotation(["portrait"])
        precondition(board.layout.pieces[0].cutout && board.layout.pieces[0].rotation == 0)
        let sample = (0..<140).map { Clip(id:String($0),size:"\([100,700,1500,2100,6000][$0%5]) × 1200") }
        for count in [1,2,3,6,7,15,16,30,31,140] {
            board.clear()
            let clips = Array(sample.prefix(count))
            board.collect(clips + clips)
            let state = board.layout
            precondition(board.isOpen && state.pieces.count == count)
            for (i,p) in state.pieces.enumerated() {
                precondition(CGRect(origin:.zero,size:state.size).contains(p.frame))
                for q in state.pieces.prefix(i) { precondition(!q.frame.intersects(p.frame)) }
            }
        }
        board.clear()
        board.collect(Array(sample[1...4]))
        let original = board.layout
        let p = original.pieces[0]
        let shifted = BoardTransform.move([p],by:CGSize(width:-999,height:22))[0].frame
        precondition(shifted.minX == 0 && shifted.minY == p.frame.minY+22)
        let resized = BoardTransform.scale([BoardPiece(id:p.id,frame:shifted)],from:.bottomRight,by:CGSize(width:500,height:50))[0].frame
        precondition(resized.width > shifted.width && resized.maxX <= BoardLayout.width)
        precondition(abs(resized.width/resized.height - shifted.width/shifted.height) < 0.00001)
        board.transform([BoardPiece(id:p.id,frame:resized)])
        board.collect([sample[5]])
        precondition(board.layout.pieces[0].frame == resized)
        board.close()
        let restored = ReferenceBoard(defaults:defaults)
        precondition(restored.layout == board.layout && !restored.isOpen)
        restored.collect([sample[5]])
        precondition(restored.isOpen && restored.layout == board.layout)
        board.undo(); board.undo()
        precondition(board.layout == original)
        board.redo()
        precondition(board.layout.pieces.first?.frame == resized)
        board.undo()
        let group = Set(original.pieces.prefix(2).map(\.id))
        board.layer(group,front:true)
        precondition(board.layout.pieces.suffix(2).map(\.id) == original.pieces.prefix(2).map(\.id))
        board.remove(group)
        precondition(board.ids.isDisjoint(with:group))
        board.undo(); board.undo()
        precondition(board.layout == original)
        board.remove([p.id])
        board.reconcile(Set(sample.dropFirst(2).map(\.id)))
        board.undo()
        precondition(!board.ids.contains(p.id))
        board.clear()
        board.undo()
        precondition(board.ids.count == 3)
        let old = board.layout.pieces[0]
        board.rotate([old.id],by:.pi/3)
        board.undo()
        board.reconcile(board.ids.subtracting([old.id]).union(["upgraded"]), replacements:[old.id:"upgraded"])
        precondition(board.layout.pieces.first?.frame == old.frame && board.ids.contains("upgraded"))
        board.redo()
        precondition(board.ids.contains("upgraded") && !board.ids.contains(old.id))
        board.undo()
        precondition(board.ids.contains("upgraded"))
        print("Board layout, move, resize, deduplication, restore, undo, and removal passed")
    }
}
