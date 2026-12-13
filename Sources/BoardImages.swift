import AppKit
import ImageIO

@MainActor final class BoardImages {
    private final class Preview {
        let image: NSImage
        let limit: Int
        init(_ bitmap: CGImage, limit: Int) {
            image = NSImage(cgImage: bitmap, size: .zero)
            self.limit = max(bitmap.width, bitmap.height) < limit ? 2400 : limit
        }
    }

    private let cache = NSCache<NSString, Preview>()
    private let queue = OperationQueue()
    private var pending = Set<String>()
    private var retryAfter = [String: Date]()

    init() {
        cache.countLimit = 64
        cache.totalCostLimit = 128 * 1024 * 1024
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
    }

    func image(for clip: Clip, pixelSize: CGFloat, cutout:Bool, redraw: @escaping @MainActor () -> Void) -> NSImage? {
        guard !clip.video, cutout || pixelSize > 400 else { return thumb(clip) }
        let id = cutout ? "cutout-" + clip.id : clip.id
        let cached = cache.object(forKey: id as NSString)
        // Decode at discrete sizes so a continuous resize only triggers a few reads.
        let limit = pixelSize <= 800 ? 800 : pixelSize <= 1600 ? 1600 : 2400
        if (cached?.limit ?? 0) < limit, (retryAfter[id] ?? .distantPast) < Date(),
           pending.insert(id).inserted {
            queue.addOperation { [weak self] in
                let bitmap = Self.decode(cutout ? BoardCutout.url(for:clip) : clip.file, limit: limit)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.pending.remove(id)
                    guard let bitmap else {
                        self.retryAfter[id] = Date().addingTimeInterval(30)
                        return
                    }
                    self.retryAfter[id] = nil
                    self.cache.setObject(Preview(bitmap, limit: limit), forKey: id as NSString,
                                         cost: bitmap.bytesPerRow * bitmap.height)
                    redraw()
                }
            }
        }
        return cached?.image ?? thumb(clip)
    }

    nonisolated private static func decode(_ url: URL, limit: Int) -> CGImage? {
        guard !Cloud.cold(url), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: limit
        ] as CFDictionary)
    }
}
