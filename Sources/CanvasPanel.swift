import SwiftUI
import UniformTypeIdentifiers

struct CanvasPanel: View {
    @ObservedObject var board: ReferenceBoard
    let clips: [Clip]
    let dragged: [Clip]
    let focus: () -> Void
    let importFiles: ([NSItemProvider]) -> Bool
    let showOriginal: (String) -> Void
    @LocalState private var selection = Set<String>()
    @LocalState private var zoom: CGFloat = 1

    @LocalState private var dropTarget = false
    @LocalState private var progress = ""
    private var working:Bool { !progress.isEmpty }
    @LocalState private var notice = ""
    @LocalState private var error: String?
    private var lookup: [String:Clip] {
        let ids = board.ids
        return Dictionary(clips.lazy.filter { ids.contains($0.id) }.map { ($0.id,$0) },uniquingKeysWith:{ a,_ in a })
    }

    private func snapshot(selected: Bool) -> [(clip:Clip, frame:CGRect, rotation:CGFloat, cutout:Bool)] {
        let byID = lookup
        let pieces = board.layout.pieces.filter { !selected || selection.contains($0.id) }
        return pieces.compactMap { piece in byID[piece.id].map { ($0,piece.frame,piece.rotation,piece.cutout) } }
    }

    private func setBackgroundRemoved(_ ids:Set<String>, _ enabled:Bool) {
        guard !working else { return }
        if !enabled { board.setCutout(ids,enabled:false); return }
        let byID = lookup
        let targets = board.layout.pieces.filter { ids.contains($0.id) && !$0.cutout }
            .compactMap { byID[$0.id] }.filter { !$0.video }
        guard !targets.isEmpty else { return }
        progress = "Removing background…"
        Task { @MainActor in
            defer { progress = "" }
            var done = Set<String>()
            var failures = [String]()
            for (index,clip) in targets.enumerated() {
                if targets.count > 1 { progress = "Removing backgrounds · \(index+1)/\(targets.count)" }
                do {
                    _ = try await Task.detached(priority:.userInitiated) { try BoardCutout.create(for:clip) }.value
                    done.insert(clip.id)
                } catch { failures.append(error.localizedDescription) }
            }
            // Apply the cutouts to the latest layout. The user can move items during processing.
            board.setCutout(done,enabled:true)
            if let first = failures.first {
                error = targets.count == 1 ? first : "\(failures.count) of \(targets.count) unchanged. \(first)"
            }
        }
    }

    private func flash(_ message:String) {
        notice = message
        DispatchQueue.main.asyncAfter(deadline:.now()+1.8) { if notice == message { notice = "" } }
    }

    private func copyFiles() {
        guard !board.layout.pieces.isEmpty else { return }
        let files=snapshot(selected: !selection.isEmpty).map { $0.clip }
        guard files.count == (selection.isEmpty ? board.layout.pieces.count : selection.count) else {
            error="One of the references is missing."
            return
        }
        let change=NSPasteboard.general.changeCount
        progress="Preparing originals…"
        Task {
            defer { progress="" }
            do{
                try await prepareOriginals(files)
                let pb=NSPasteboard.general
                guard change==pb.changeCount else{error="Clipboard changed. Copy again to replace it.";return}
                pb.clearContents()
                guard pb.writeObjects(files.map{$0.file as NSURL}) else{error="Couldn’t copy the files.";return}
                flash(files.count==1 ? "Copied 1 original":"Copied \(files.count) originals")
            }catch{self.error=error.localizedDescription}
        }
    }

    private func render(save: Bool, selected: Bool = false) {
        guard !working else { return }
        var size = board.layout.size
        var content = snapshot(selected:selected)
        guard !content.isEmpty else { return }
        guard content.count == (selected ? selection.count : board.layout.pieces.count) else { error = "Missing reference on canvas."; return }
        if selected {
            let box = BoardTransform.bounds(board.layout.pieces.filter { selection.contains($0.id) })
            size = box.size
            content = content.map { ($0.clip,$0.frame.offsetBy(dx:-box.minX,dy:-box.minY),$0.rotation,$0.cutout) }
        }
        var destination:URL?
        if save {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "Input Index.png"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        }
        let canvasSize = size, snapshot = content, output = destination
        let change=NSPasteboard.general.changeCount
        progress = "Loading originals and rendering…"
        Task {
            defer { progress = "" }
            do {
                let data = try await Task.detached(priority:.userInitiated) {
                    let png = try CanvasExport.png(snapshot,size:canvasSize,transparent:selected)
                    if let output { try png.write(to:output,options:.atomic) }
                    return png
                }.value
                if output != nil { flash("PNG exported") }
                else {
                    let pb = NSPasteboard.general
                    guard pb.changeCount==change else{throw LibraryError("Clipboard changed. Copy again to replace it.")}
                    pb.clearContents()
                    guard pb.setData(data,forType:.png) else { error = "Couldn’t copy the canvas."; return }
                    flash(selected ? "Selection copied":"Canvas copied")
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func tool(_ icon:String,_ label:String,_ action:@escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:12)).frame(width:26,height:28).contentShape(Rectangle())
        }.accessibilityLabel(Text(label)).help(Text(label))
    }

    private var header: some View {
        let empty = board.layout.pieces.isEmpty
        let picked = board.layout.pieces.filter { selection.contains($0.id) }
        let byID = lookup
        return HStack(spacing:1) {
            Button(action:board.close) {
                HStack(spacing:6) {
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold))
                    Text("Canvas").font(.system(size:13,weight:.semibold))
                    Text(selection.isEmpty ? String(board.layout.pieces.count) : "\(selection.count)/\(board.layout.pieces.count)")
                        .font(.system(size:11)).monospacedDigit().foregroundStyle(.secondary)
                }.frame(height:30).contentShape(Rectangle())
            }.accessibilityLabel("Collapse canvas")
             .accessibilityValue("\(selection.count) of \(board.layout.pieces.count) selected")
             .help("Collapse canvas")
            Spacer(minLength:2)
            tool("arrow.uturn.backward","Undo canvas edit",board.undo).disabled(!board.canUndo)
            tool("arrow.uturn.forward","Redo canvas edit",board.redo).disabled(!board.canRedo)
            tool("square.grid.2x2","Auto-arrange",board.arrange).disabled(empty)
            Menu {
                if picked.count == 1,let piece = picked.first {
                    Button("Show Original in Grid") { showOriginal(piece.id) }
                    Divider()
                }
                if picked.contains(where:{ !$0.cutout && byID[$0.id]?.video == false }) {
                    Button("Remove Background") { setBackgroundRemoved(selection,true) }.disabled(working)
                }
                if picked.contains(where:{ $0.cutout }) {
                    Button("Restore Background") { setBackgroundRemoved(selection,false) }.disabled(working)
                }
                if !picked.isEmpty {
                    Button("Rotate Left 90°") { board.rotate(selection,by:-.pi/2) }
                    Button("Rotate Right 90°") { board.rotate(selection,by:.pi/2) }
                    Button("Reset Rotation") { board.resetRotation(selection) }.disabled(!picked.contains { $0.rotation != 0 })
                    Divider()
                }
                Button("Select all") { selection = board.ids }.disabled(empty)
                Button("Remove selection") { board.remove(selection) }.disabled(selection.isEmpty)
                Button("Bring to front") { board.layer(selection,front:true) }.disabled(selection.isEmpty)
                Button("Send to back") { board.layer(selection,front:false) }.disabled(selection.isEmpty)
                Divider()
                Button("Clear canvas",role:.destructive,action:board.clear).disabled(empty)
            } label: { Image(systemName:"ellipsis").frame(width:23,height:26) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("More canvas actions").help("More canvas actions")
            tool(board.expanded ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right",
                 board.expanded ? "Restore panel width":"Expand canvas") { board.expanded.toggle() }
        }.padding(.horizontal,12).frame(height:38)
    }

    private var sheet: some View {
        GeometryReader { geo in
            BoardEditor(board:board,clips:lookup,viewport:geo.size,selection:$selection,zoom:$zoom,focus:focus,
                        copyImage:{render(save:false,selected:!selection.isEmpty)},copyFiles:copyFiles,
                        showOriginal:showOriginal,setBackgroundRemoved:setBackgroundRemoved,working:working)
                .frame(width:geo.size.width,height:geo.size.height)
                .overlay {
                    if board.layout.pieces.isEmpty {
                        VStack(spacing:8) {
                            Image(systemName:"square.on.square").font(.system(size:20))
                            Text("Drop references here").font(.system(size:13,weight:.medium))
                            Text("Select in the library and press C").font(.system(size:11)).opacity(0.7)
                        }.foregroundStyle(.black.opacity(0.6))
                         .position(x:geo.size.width/2,y:min(geo.size.height/2,geo.size.width*zoom/2))
                         .allowsHitTesting(false)
                    }
                }
                .overlay { if dropTarget { Rectangle().strokeBorder(.blue,lineWidth:2) } }
        }
        .onDrop(of:[UTType.fileURL],isTargeted:$dropTarget) { providers in
            guard !dragged.isEmpty else { return importFiles(providers) }
            board.collect(dragged)
            focus()
            return true
        }
    }

    private var footer: some View {
        HStack(spacing:0) {
            tool("minus","Zoom out") { zoom = max(0.25,zoom/1.25) }.disabled(zoom <= 0.25)
            Button { zoom = 1 } label: {
                Text("\(Int((zoom*100).rounded()))%").monospacedDigit().frame(width:43,height:28)
            }.help("Fit canvas width")
            tool("plus","Zoom in") { zoom = min(5,zoom*1.25) }.disabled(zoom >= 5)
            Spacer(minLength:4)
            HStack(spacing:12) {
                Menu {
                    if !selection.isEmpty {
                        Button("Copy selection as PNG") { render(save:false,selected:true) }
                        Button("Copy original files",action:copyFiles)
                        Button("Export selection as PNG…") { render(save:true,selected:true) }
                        Divider()
                    }
                    Button("Copy canvas as PNG") { render(save:false) }
                    if selection.isEmpty { Button("Copy original files",action:copyFiles) }
                } label: {
                    HStack(spacing:4) {
                        Text("Copy")
                        Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold))
                    }
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Copy image or individual files")
                Button { render(save:true) } label: {
                    HStack(spacing:5) {
                        Text("Export")
                        Image(systemName:"arrow.up.right").font(.system(size:10,weight:.medium))
                    }.padding(.horizontal,10).frame(height:25)
                        .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(.black.opacity(0.18)))
                }.help("Export the entire canvas as PNG").accessibilityLabel("Export canvas as PNG")
            }.disabled(board.layout.pieces.isEmpty || working)
        }.font(.system(size:12,weight:.medium)).padding(.leading,7).padding(.trailing,12).frame(height:42)
    }

    var body: some View {
        VStack(spacing:0) {
            header
            Divider()
            sheet
            Divider()
            footer
        }
        .overlay(alignment:.bottom) {
            if working || !notice.isEmpty {
                Text(working ? progress : notice).font(.caption).padding(8)
                    .foregroundStyle(.white).background(.black.opacity(0.85)).padding(.bottom,50)
            }
        }
        .buttonStyle(.plain)
        .tint(.black)
        .background { Color.white.ignoresSafeArea(.container, edges:.vertical) }
        .environment(\.colorScheme, .light)
        .onChange(of:board.layout) { _,_ in selection.formIntersection(board.ids) }
        .alert("Canvas",isPresented:Binding(get:{error != nil},set:{if !$0{error=nil}})) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
}
