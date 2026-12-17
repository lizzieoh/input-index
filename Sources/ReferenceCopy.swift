import AppKit

extension BoardLayout {
    // Export the same layout whether the canvas panel is open or collapsed.
    func png(clips: [Clip], selection: Set<String>? = nil) throws -> Data {
        let items = pieces.filter { selection?.contains($0.id) ?? true }
        guard !items.isEmpty, selection == nil || items.count == selection?.count else {
            throw LibraryError("Missing reference on canvas.")
        }
        let ids = Set(items.map(\.id))
        let byID = Dictionary(clips.lazy.filter { ids.contains($0.id) }.map { ($0.id, $0) },
                              uniquingKeysWith: { first, _ in first })
        let box = selection == nil ? CGRect(origin: .zero, size: size) : BoardTransform.bounds(items)
        let content = try items.map { piece in
            guard let clip = byID[piece.id] else { throw LibraryError("Missing reference on canvas.") }
            let frame = piece.frame.offsetBy(dx: -box.minX, dy: -box.minY)
            return (clip, frame, piece.rotation, piece.cutout)
        }
        return try CanvasExport.png(content, size: box.size, transparent: selection != nil)
    }
}

enum ReferenceCopy {
    case originals([Clip])
    case canvas(BoardLayout, [Clip], selection: Set<String>? = nil)

    @MainActor
    func write(to board: NSPasteboard, ifUnchanged change: Int) async throws {
        func checkClipboard() throws {
            guard board.changeCount == change else { throw LibraryError("Clipboard changed. Copy again.") }
        }
        switch self {
        case .originals(let clips):
            guard !clips.isEmpty else { throw LibraryError("No references selected.") }
            try await prepareOriginals(clips)
            if clips.count == 1, let clip = clips.first, !clip.video,
               let image = await Task.detached(priority: .userInitiated, operation: {
                   ImageClipboard.prepare(clip.file)
               }).value {
                try checkClipboard()
                guard image.write(to: board) else { throw LibraryError("Couldn’t copy the image.") }
            } else {
                try checkClipboard()
                board.clearContents()
                guard board.writeObjects(clips.map { $0.file as NSURL }) else {
                    throw LibraryError("Couldn’t copy the files.")
                }
            }
        case .canvas(let layout, let clips, let selection):
            let data = try await Task.detached(priority: .userInitiated) {
                try layout.png(clips: clips, selection: selection)
            }.value
            try checkClipboard()
            board.clearContents()
            guard board.setData(data, forType: .png) else { throw LibraryError("Couldn’t copy the canvas.") }
        }
    }
}
