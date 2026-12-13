import CoreImage
import CryptoKit
import Foundation
import ImageIO
import Vision

enum BoardCutout {
    private enum Failure: LocalizedError {
        case video, unavailable, noSubject, analysis, save
        var errorDescription: String? {
            switch self {
            case .video: return "Select a still image to remove its background."
            case .unavailable: return "Couldn’t read the original image. Check your library or Dropbox."
            case .noSubject: return "No clear subject found. Try an image with a more distinct foreground."
            case .analysis: return "This Mac couldn’t separate the subject from the background."
            case .save: return "Couldn’t save the cutout. Check available storage and try again."
            }
        }
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func url(for clip: Clip) -> URL {
        // Clip IDs are content hashes. Keep arbitrary imported IDs safe as file names too.
        let key = SHA256.hash(data: Data(clip.id.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(".canvas-cutouts", isDirectory: true)
            .appendingPathComponent(key + ".png", isDirectory: false)
    }

    /// Synchronous. Call off the main thread and only update the board after success.
    static func create(for clip: Clip) throws -> URL {
        try autoreleasepool {
            guard !clip.video else { throw Failure.video }
            let destination = url(for: clip)
            if let source = CGImageSourceCreateWithURL(destination as CFURL, nil),
               CGImageSourceGetStatus(source) == .statusComplete,
               CGImageSourceGetCount(source) > 0 { return destination }

            // Normalize EXIF orientation before segmentation so Vision and the canvas
            // both use the same upright pixel coordinates, including mirrored photos.
            guard let original = CIImage(contentsOf: clip.file, options: [.applyOrientationProperty: true]),
                  let image = context.createCGImage(original, from: original.extent) else {
                throw Failure.unavailable
            }
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do { try handler.perform([request]) }
            catch { throw Failure.analysis }
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
                throw Failure.noSubject
            }
            let buffer: CVPixelBuffer
            do {
                buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances,
                                                             from: handler, croppedToInstancesExtent: false)
            } catch { throw Failure.analysis }

            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let png = context.pngRepresentation(of: CIImage(cvPixelBuffer: buffer),
                                                       format: .RGBA8, colorSpace: space) else {
                throw Failure.save
            }
            do {
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try png.write(to: destination, options: .atomic)
            } catch { throw Failure.save }
            return destination
        }
    }
}
