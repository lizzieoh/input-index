import SwiftUI
import AppKit

struct BoardEditor: NSViewRepresentable {
    let board: ReferenceBoard
    let clips: [String:Clip]
    let viewport: CGSize
    @Binding var selection: Set<String>
    @Binding var zoom: CGFloat
    let focus: () -> Void
    let copyImage: () -> Void
    let copyFiles: () -> Void
    let showOriginal: (String) -> Void
    let setBackgroundRemoved: (Set<String>,Bool) -> Void
    let working: Bool

    func makeNSView(context:Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = BoardSurface(frame:.zero)
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context) {
        (scroll.documentView as? BoardSurface)?.configure(self)
    }
}

private final class BoardSurface: NSView {
    private var editor: BoardEditor!
    private var pieces: [BoardPiece] { editor.board.layout.pieces }
    private var interaction = BoardInteraction()
    private var scale: CGFloat = 1
    private var origin = CGPoint.zero
    private var tracker: NSTrackingArea?
    private var hover: String?
    private var lastTarget: String?
    private var pressed: CGPoint?
    private let images = BoardImages()
    private let blue = NSColor(srgbRed:0.04,green:0.57,blue:0.98,alpha:1)
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }

    func configure(_ new:BoardEditor) {
        let old = editor
        let oldScale = scale
        let center = point(CGPoint(x:visibleRect.midX,y:visibleRect.midY))
        editor = new
        if pressed == nil { interaction.selection = new.selection.intersection(new.board.ids) }
        let viewport = new.viewport
        scale = max(1,viewport.width-32) / BoardLayout.width * new.zoom
        let width = BoardLayout.width * scale
        origin = CGPoint(x:max(16,(viewport.width-width)/2),y:18)
        let height = new.board.layout.size.height * scale
        setFrameSize(CGSize(width:max(viewport.width,width+32),height:max(viewport.height,height+54)))
        if let target = new.board.scrollTo, lastTarget != target,
           let piece = pieces.first(where:{$0.id == target}) {
            scrollToVisible(rect(piece.visualBounds).insetBy(dx:-10,dy:-10))
        } else if old != nil && oldScale != scale {
            let selected = interaction.selected(pieces)
            let box = BoardTransform.bounds(selected)
            let anchor = selected.isEmpty ? center : CGPoint(x:box.midX,y:box.midY)
            let loc = screen(anchor)
            scroll(CGPoint(x:loc.x-viewport.width/2,y:loc.y-viewport.height/2))
        }
        lastTarget = new.board.scrollTo
        needsDisplay = true
    }
    private func point(_ p:CGPoint) -> CGPoint { CGPoint(x:(p.x-origin.x)/scale,y:(p.y-origin.y)/scale) }
    private func screen(_ p:CGPoint) -> CGPoint { CGPoint(x:origin.x+p.x*scale,y:origin.y+p.y*scale) }
    private func rect(_ f:CGRect) -> CGRect { CGRect(origin:screen(f.origin),size:CGSize(width:f.width*scale,height:f.height*scale)) }
    private func local(_ event:NSEvent) -> CGPoint { convert(event.locationInWindow,from:nil) }
    private func outline(_ r:CGRect, width:CGFloat = 1) {
        let path = NSBezierPath(rect:r)
        blue.setStroke()
        path.lineWidth = width
        path.stroke()
    }

    private func drawOutline(_ group:[BoardPiece], width:CGFloat) {
        let path = NSBezierPath()
        path.move(to:screen(BoardTransform.corner(.topLeft,of:group)))
        for corner in [BoardCorner.topRight,.bottomRight,.bottomLeft] {
            path.line(to:screen(BoardTransform.corner(corner,of:group)))
        }
        path.close()
        blue.setStroke()
        path.lineWidth = width
        path.stroke()
    }

    // The stem and hit target stay the same physical size while zooming.
    private func rotationHandle(_ group:[BoardPiece]) -> (edge:CGPoint,knob:CGPoint) {
        let a = screen(BoardTransform.corner(.topLeft,of:group))
        let b = screen(BoardTransform.corner(.topRight,of:group))
        let edge = CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
        let angle = group.count == 1 ? group[0].rotation : 0
        let length:CGFloat = 18
        let knob = CGPoint(x:edge.x+length*sin(angle), y:edge.y-length*cos(angle))
        return (edge,knob)
    }
    private func onRotationHandle(_ location:CGPoint) -> Bool {
        let group = interaction.selected(pieces)
        guard !group.isEmpty else { return false }
        let knob = rotationHandle(group).knob
        return hypot(location.x-knob.x,location.y-knob.y) <= 9
    }
    private func drawSelection(_ group:[BoardPiece]) {
        let r = rect(BoardTransform.bounds(group))
        if group.count > 1 { for p in group { drawOutline([p],width:0.8) } }
        drawOutline(group,width:1.5)
        for corner in BoardCorner.allCases {
            let location = screen(BoardTransform.corner(corner,of:group))
            let square = CGRect(x:location.x-3.5,y:location.y-3.5,width:7,height:7)
            NSColor.white.setFill()
            square.fill()
            outline(square,width:1.3)
        }
        let handle = rotationHandle(group)
        let stem = NSBezierPath()
        stem.move(to:handle.edge)
        stem.line(to:handle.knob)
        stem.stroke()
        let knob = NSBezierPath(ovalIn:CGRect(x:handle.knob.x-4,y:handle.knob.y-4,width:8,height:8))
        NSColor.white.setFill()
        knob.fill()
        knob.lineWidth = 1.5
        knob.stroke()

        let bounds = group.count == 1 ? group[0].frame : BoardTransform.bounds(group)
        let angle = group.count == 1 ? group[0].rotation : interaction.rotationDelta
        let dimensions = "\(Int(bounds.width.rounded())) × \(Int(bounds.height.rounded()))"
        let text = (interaction.isRotating ? "\(Int((angle*180 / .pi).rounded()))°" : dimensions) as NSString
        let attributes:[NSAttributedString.Key:Any] = [.font:NSFont.monospacedDigitSystemFont(ofSize:11,weight:.medium),.foregroundColor:NSColor.white]
        let size = text.size(withAttributes:attributes)
        let x = min(max(visibleRect.minX+6,r.midX-size.width/2),visibleRect.maxX-size.width-6)
        // Do not cover the rotation knob when the image is upside down.
        let below = max(r.maxY,handle.knob.y+4)+10
        let above = min(r.minY,handle.knob.y-4)-24
        let y = below+size.height+4 <= visibleRect.maxY ? below :
            (above >= visibleRect.minY+4 ? above : visibleRect.maxY-size.height-8)
        let label = CGRect(origin:CGPoint(x:x,y:y),size:size)
        blue.setFill()
        NSBezierPath(roundedRect:label.insetBy(dx:-5,dy:-2),xRadius:3,yRadius:3).fill()
        text.draw(at:label.origin,withAttributes:attributes)
    }

    override func draw(_ dirtyRect:NSRect) {
        guard editor != nil,let context = NSGraphicsContext.current else { return }
        NSColor.white.setFill()
        dirtyRect.fill()
        context.imageInterpolation = .high
        let cg = context.cgContext
        for original in pieces {
            let p = interaction.display(original)
            guard rect(p.visualBounds).intersects(dirtyRect),let clip = editor.clips[p.id] else { continue }
            let r = rect(p.frame)
            let pixels = max(r.width,r.height) * (window?.backingScaleFactor ?? 2)
            cg.saveGState()
            cg.translateBy(x:r.midX,y:r.midY)
            cg.rotate(by:p.rotation)
            if let image = images.image(for:clip,pixelSize:pixels,cutout:p.cutout,redraw:{ [weak self] in self?.needsDisplay = true }) {
                let factor = min(r.width/max(image.size.width,1),r.height/max(image.size.height,1))
                let w = image.size.width*factor, h = image.size.height*factor
                image.draw(in:CGRect(x:-w/2,y:-h/2,width:w,height:h),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            } else {
                NSColor(white:0.92,alpha:1).setFill()
                CGRect(x:-r.width/2,y:-r.height/2,width:r.width,height:r.height).fill()
            }
            cg.restoreGState()
        }
        if let hover, pressed == nil, let p = pieces.first(where:{$0.id == hover}) { drawOutline([p],width:1) }
        let group = interaction.selected(pieces)
        if !group.isEmpty { drawSelection(group) }
        if let box = interaction.marquee {
            blue.withAlphaComponent(0.10).setFill()
            rect(box).fill()
            outline(rect(box))
        }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracker { removeTrackingArea(tracker) }
        let area = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.mouseMoved,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
        tracker = area
        addTrackingArea(area)
    }
    override func mouseMoved(with event:NSEvent) {
        guard editor != nil else { return }
        let p = point(local(event))
        let id = pieces.last(where:{$0.contains(p)})?.id
        if id != hover { hover = id; needsDisplay = true }
        if onRotationHandle(local(event)) { NSCursor.openHand.set(); return }
        if let corner = interaction.handle(at:p,in:pieces,radius:8/scale) {
            if #available(macOS 15.0, *) {
                switch corner {
                case .bottomLeft,.topRight: NSCursor.frameResize(position:.topRight,directions:.all).set()
                case .topLeft,.bottomRight: NSCursor.frameResize(position:.topLeft,directions:.all).set()
                }
            }
        } else { NSCursor.arrow.set() }
    }
    override func mouseExited(with event:NSEvent) { hover = nil; needsDisplay = true; NSCursor.arrow.set() }
    private func syncSelection() {
        if interaction.selection != editor.selection { editor.selection = interaction.selection }
        needsDisplay = true
    }
    override func mouseDown(with event:NSEvent) {
        window?.makeFirstResponder(self)
        editor.focus()
        let location = local(event)
        pressed = location
        let add = !event.modifierFlags.intersection([.shift,.command]).isEmpty
        let rotating = onRotationHandle(location)
        if rotating { NSCursor.closedHand.set() }
        interaction.begin(point(location),pieces:pieces,radius:8/scale,additive:add,rotating:rotating)
        syncSelection()
    }
    override func mouseDragged(with event:NSEvent) {
        guard let pressed else { return }
        let location = local(event)
        guard hypot(location.x-pressed.x,location.y-pressed.y) > 1.5 || !interaction.preview.isEmpty else { return }
        interaction.track(point(location),pieces:pieces,snap:event.modifierFlags.contains(.shift))
        if !interaction.preview.isEmpty {
            let bottom = interaction.preview.values.map { $0.visualBounds.maxY }.max() ?? 0
            let height = (bottom + BoardLayout.margin)*scale+54
            if height > frame.height { setFrameSize(CGSize(width:frame.width,height:height)) }
        }
        autoscroll(with:event)
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        guard pressed != nil else { return }
        if interaction.isRotating { NSCursor.arrow.set() }
        let changed = interaction.finish()
        pressed = nil
        hover = nil
        if !changed.isEmpty { editor.board.transform(changed) }
        syncSelection()
    }

    override func selectAll(_ sender:Any?) { interaction.selection = editor.board.ids; syncSelection() }
    @objc private func removeSelection() { editor.board.remove(interaction.selection); interaction.selection = []; syncSelection() }
    @objc private func raiseSelection() { editor.board.layer(interaction.selection,front:true) }
    @objc private func lowerSelection() { editor.board.layer(interaction.selection,front:false) }
    @objc private func copySelection() { editor.copyImage() }
    @objc private func copyOriginals() { editor.copyFiles() }

    @objc private func revealOriginal(_ item:NSMenuItem) {
        if let id = item.representedObject as? String { editor.showOriginal(id) }
    }
    @objc private func removeBackground() { editor.setBackgroundRemoved(interaction.selection,true) }
    @objc private func restoreBackground() { editor.setBackgroundRemoved(interaction.selection,false) }
    @objc private func rotateLeft() { editor.board.rotate(interaction.selection,by: -.pi/2) }
    @objc private func rotateRight() { editor.board.rotate(interaction.selection,by: .pi/2) }
    @objc private func resetRotation() { editor.board.resetRotation(interaction.selection) }

    override func menu(for event:NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        editor.focus()
        let p = point(local(event))
        let hit = pieces.last(where:{ $0.contains(p) })
        if let hit, !interaction.selection.contains(hit.id) {
            interaction.selection = [hit.id]; syncSelection()
        }
        let menu = NSMenu()
        func item(_ name:String,_ action:Selector) {
            menu.addItem(withTitle:name,action:action,keyEquivalent:"").target = self
        }
        if let hit {
            let reveal = menu.addItem(withTitle:"Show Original in Grid",action:#selector(revealOriginal(_:)),keyEquivalent:"")
            reveal.target = self
            reveal.representedObject = hit.id
            menu.addItem(.separator())
        }
        if !interaction.selection.isEmpty {
            let group = interaction.selected(pieces)
            if !editor.working && group.contains(where:{ !$0.cutout && editor.clips[$0.id]?.video == false }) {
                item("Remove Background",#selector(removeBackground))
            }
            if !editor.working && group.contains(where:{ $0.cutout }) {
                item("Restore Background",#selector(restoreBackground))
            }
            item("Rotate Left 90°",#selector(rotateLeft))
            item("Rotate Right 90°",#selector(rotateRight))
            if group.contains(where:{ $0.rotation != 0 }) { item("Reset Rotation",#selector(resetRotation)) }
            menu.addItem(.separator())
            item("Copy selection as PNG",#selector(copySelection))
            item("Copy original files",#selector(copyOriginals))
            menu.addItem(.separator())
            item("Bring to front",#selector(raiseSelection))
            item("Send to back",#selector(lowerSelection))
            menu.addItem(.separator())
            item("Remove from canvas",#selector(removeSelection))
        }
        item("Select all",#selector(selectAll(_:)))
        return menu
    }
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        guard window?.firstResponder === self,event.modifierFlags.contains(.command),pressed == nil else {
            return super.performKeyEquivalent(with:event)
        }
        let shift = event.modifierFlags.contains(.shift)
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "a": selectAll(nil)
        case "c": shift ? copyOriginals() : copySelection()
        case "z": shift ? editor.board.redo() : editor.board.undo()
        case "]": raiseSelection()
        case "[": lowerSelection()
        case "0": editor.zoom = 1
        case "+","=": editor.zoom = min(5,editor.zoom*1.25)
        case "-": editor.zoom = max(0.25,editor.zoom/1.25)
        default: return super.performKeyEquivalent(with:event)
        }
        return true
    }
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 53 {
            if pressed != nil { _ = interaction.finish(cancel:true); configure(editor); pressed = nil }
            else { interaction.selection = [] }
            syncSelection()
            return
        }
        guard pressed == nil else { return }
        let step:CGFloat = event.modifierFlags.contains(.shift) ? 10:1
        var delta = CGSize.zero
        switch event.keyCode {
        case 51,117: removeSelection(); return
        case 123: delta.width = -step
        case 124: delta.width = step
        case 125: delta.height = step
        case 126: delta.height = -step
        default: super.keyDown(with:event); return
        }
        editor.board.transform(BoardTransform.move(interaction.selected(pieces),by:delta))
    }
    override func magnify(with event:NSEvent) {
        editor.zoom = min(5,max(0.25,editor.zoom*(1+event.magnification)))
    }
}
