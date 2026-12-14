import SwiftUI
import ImageIO
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Animated emote rendering (M3) via ImageIO frame extraction.
///
/// Supports animated GIF and animated WebP as far as the OS ImageIO
/// codecs do (iOS 17+ decodes animated WebP frames); anything that
/// decodes to a single frame renders statically. Decoded frame sets
/// are cached by URL. When `animated` is false (preference off or
/// Reduce Motion), only the first frame is shown and no timer runs.
/// Load failure falls back to the emote name text, matching the
/// previous AsyncImage placeholder behaviour.
struct AnimatedEmoteImage: View {
    let url: URL?
    let name: String
    var size: CGFloat = 24
    var animated: Bool = true
    @State private var frames: [PlatformImage] = []
    @State private var delays: [Double] = []
    @State private var frameIndex = 0
    @State private var failed = false

    var body: some View {
        Group {
            if let frame = frames[safe: frameIndex] ?? frames.first {
                Image(platformImage: frame).resizable().scaledToFit()
            } else if failed {
                Text(name).font(.caption2)
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(name)
        .task(id: url) { await load() }
        .task(id: "\(url?.absoluteString ?? "")|\(animated)|\(frames.count)") {
            guard animated, frames.count > 1 else { frameIndex = 0; return }
            while !Task.isCancelled {
                let delay = delays[safe: frameIndex] ?? 0.1
                do { try await Task.sleep(for: .seconds(max(0.02, delay))) }
                catch { return }
                frameIndex = (frameIndex + 1) % frames.count
            }
        }
    }

    private func load() async {
        frames = []; delays = []; frameIndex = 0; failed = false
        guard let url else { failed = true; return }
        if let cached = EmoteFrameCache.shared.frames(for: url) {
            frames = cached.images; delays = cached.delays; return
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let decoded = EmoteFrameDecoder.decode(data), !decoded.images.isEmpty
            else { failed = true; return }
            EmoteFrameCache.shared.store(decoded, for: url)
            frames = decoded.images; delays = decoded.delays
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

#if os(macOS)
typealias PlatformImage = NSImage
extension Image {
    init(platformImage: NSImage) { self.init(nsImage: platformImage) }
}
#else
typealias PlatformImage = UIImage
extension Image {
    init(platformImage: UIImage) { self.init(uiImage: platformImage) }
}
#endif

struct DecodedEmoteFrames {
    var images: [PlatformImage]
    var delays: [Double]
}

enum EmoteFrameDecoder {
    /// Extract frames + per-frame delays. Delay sources, in order:
    /// GIF unclamped/clamped delay, WebP/PNG frame delay properties;
    /// default 0.1s. Frames are capped to bound memory in busy chat.
    static func decode(_ data: Data, maxFrames: Int = 60) -> DecodedEmoteFrames? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = min(CGImageSourceGetCount(source), maxFrames)
        guard count > 0 else { return nil }
        var images: [PlatformImage] = []
        var delays: [Double] = []
        for index in 0..<count {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            #if os(macOS)
            images.append(NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)))
            #else
            images.append(UIImage(cgImage: cgImage))
            #endif
            delays.append(frameDelay(source: source, index: index))
        }
        guard !images.isEmpty else { return nil }
        return DecodedEmoteFrames(images: images, delays: delays)
    }

    private static func frameDelay(source: CGImageSource, index: Int) -> Double {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        else { return 0.1 }
        for containerKey in [kCGImagePropertyGIFDictionary, kCGImagePropertyWebPDictionary,
                             kCGImagePropertyPNGDictionary] {
            guard let container = properties[containerKey] as? [CFString: Any] else { continue }
            for delayKey in [kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime] {
                if let value = container[delayKey] as? Double, value > 0 { return value }
            }
            // WebP/PNG dictionaries expose delay under a plain key.
            if let value = container["DelayTime" as CFString] as? Double, value > 0 { return value }
        }
        return 0.1
    }
}

/// Bounded in-memory frame cache (decoded frames are the expensive part).
final class EmoteFrameCache: @unchecked Sendable {
    static let shared = EmoteFrameCache()
    private let cache = NSCache<NSURL, CachedFrames>()
    private init() { cache.countLimit = 200 }
    private final class CachedFrames: NSObject {
        let decoded: DecodedEmoteFrames
        init(_ decoded: DecodedEmoteFrames) { self.decoded = decoded }
    }
    func frames(for url: URL) -> DecodedEmoteFrames? { cache.object(forKey: url as NSURL)?.decoded }
    func store(_ decoded: DecodedEmoteFrames, for url: URL) {
        cache.setObject(CachedFrames(decoded), forKey: url as NSURL)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
