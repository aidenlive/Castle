import SwiftUI
import UIKit
import ImageIO
@preconcurrency import AVFoundation
import CastleKit

// Content artwork: the item's artwork URL, the photo itself, a video's first frame or a song's embedded
// art. With none, a flat geometric picture generated from the palette and the item, the same every time.

/// Where an item's picture comes from.
enum ArtworkSource: Hashable, Sendable {
    case image(URL)
    case videoFrame(URL)
    case audioArt(URL)
}

extension MediaItem {
    var artworkSource: ArtworkSource? {
        if let art = artworkUrl.flatMap(URL.init(string:)), ["http", "https"].contains(art.scheme?.lowercased() ?? "") {
            return .image(art)
        }
        guard let url = urlValue, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        switch kind {
        case .image: return .image(url)
        case .video: return (origin == .local || format == .progressive) ? .videoFrame(url) : nil
        case .audio: return origin == .local ? .audioArt(url) : nil
        }
    }
}

/// Decoded pictures, kept while the app runs.
@MainActor
final class ArtworkStore {
    static let shared = ArtworkStore()
    private let cache = NSCache<NSString, UIImage>()
    private var failed: Set<ArtworkSource> = []

    private init() { cache.countLimit = 48 }

    func cached(_ source: ArtworkSource) -> UIImage? { cache.object(forKey: Self.key(source)) }

    func image(for source: ArtworkSource) async -> UIImage? {
        if let hit = cached(source) { return hit }
        guard !failed.contains(source) else { return nil }
        guard let data = await ArtworkLoader.data(for: source), let image = UIImage(data: data) else {
            failed.insert(source)
            return nil
        }
        cache.setObject(image, forKey: Self.key(source))
        return image
    }

    private static func key(_ source: ArtworkSource) -> NSString {
        switch source {
        case let .image(u): "i:\(u.absoluteString)" as NSString
        case let .videoFrame(u): "v:\(u.absoluteString)" as NSString
        case let .audioArt(u): "a:\(u.absoluteString)" as NSString
        }
    }
}

/// Loading and downsampling off the main actor. Returns encoded bytes, which are Sendable.
enum ArtworkLoader {
    static let maxPixel: CGFloat = 1200

    static func data(for source: ArtworkSource) async -> Data? {
        switch source {
        case let .image(url):
            guard let result = try? await URLSession.shared.data(from: url) else { return nil }
            return downsample(result.0)
        case let .videoFrame(url):
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
            guard let frame = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)) else { return nil }
            return UIImage(cgImage: frame.image).jpegData(compressionQuality: 0.85)
        case let .audioArt(url):
            let asset = AVURLAsset(url: url)
            guard let metadata = try? await asset.load(.commonMetadata) else { return nil }
            let artwork = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork)
            guard let first = artwork.first, let data = try? await first.load(.dataValue) else { return nil }
            return downsample(data)
        }
    }

    static func downsample(_ data: Data) -> Data? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else { return nil }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
    }
}

/// An item's picture filling its frame; the generated picture shows until (and unless) a real one loads.
struct ArtworkView: View {
    let item: MediaItem?
    /// Seeds the generated picture when there is no item (a receiver id, a title).
    var seed: String = ""

    @State private var image: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .overlay { GeneratedArtwork(seed: item.map { $0.title + $0.id } ?? seed) }
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: item?.artworkSource) {
                guard let source = item?.artworkSource else {
                    image = nil
                    return
                }
                if let hit = ArtworkStore.shared.cached(source) {
                    image = hit
                    return
                }
                image = nil
                let loaded = await ArtworkStore.shared.image(for: source)
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: CastleMetrics.durationSlow)) { image = loaded }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Generated artwork

/// Deterministic parameters for one seed: FNV-1a over the UTF-8 bytes (Swift's `hashValue` changes every launch).
struct ArtworkRecipe: Sendable, Equatable {
    let composition: Int
    let ground: CastleRGBA
    let shapeA: CastleRGBA
    let shapeB: CastleRGBA
    let band: CastleRGBA
    let x: Double
    let y: Double
    let size: Double
    let bandHeight: Double

    init(seed: String) {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in seed.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 }
        func next() -> UInt64 {
            h = h &+ 0x9e37_79b9_7f4a_7c15
            var z = h
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return z ^ (z >> 31)
        }
        func unit() -> Double { Double(next() % 10_000) / 10_000 }

        let families = CastlePrimaryOptions.families
        let n = families.count
        let i0 = Int(next() % UInt64(n))
        let i1 = (i0 + 3 + Int(next() % 4)) % n
        let i2 = (i1 + 3 + Int(next() % 4)) % n
        let i3 = (i0 + n - 4 - Int(next() % 3)) % n
        func light(_ i: Int) -> CastleRGBA { CastlePrimaryOptions.dark[families[i]]?.primaryHover ?? CastleColors.dark.primary }
        func mid(_ i: Int) -> CastleRGBA { CastlePrimaryOptions.dark[families[i]]?.primary ?? CastleColors.dark.primary }
        func deep(_ i: Int) -> CastleRGBA { CastlePrimaryOptions.light[families[i]]?.primaryHover ?? CastleColors.light.primary }

        composition = Int(next() % 4)
        ground = light(i0)
        shapeA = mid(i1)
        shapeB = mid(i2)
        band = deep(i3)
        x = 0.08 + unit() * 0.4
        y = unit()
        size = 0.55 + unit() * 0.3
        bandHeight = 0.16 + unit() * 0.14
    }
}

/// Flat geometric artwork in the spirit of the references: a ground, a sun, a cloud, a sea.
struct GeneratedArtwork: View {
    let seed: String

    var body: some View {
        let r = ArtworkRecipe(seed: seed)
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let m = max(w, h)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color(r.ground))
                switch r.composition {
                case 0:
                    // Sun on the horizon, a long cloud, the sea.
                    Circle().fill(Color(r.shapeA))
                        .frame(width: m * r.size, height: m * r.size)
                        .position(x: w * (r.x + r.size / 2.4), y: h * 0.98)
                    Capsule().fill(Color(r.shapeB)).opacity(0.85)
                        .frame(width: w * 0.6, height: h * 0.18)
                        .position(x: w * 0.9, y: h * (0.18 + r.y * 0.2))
                    Rectangle().fill(Color(r.band))
                        .frame(width: w, height: h * r.bandHeight)
                        .position(x: w / 2, y: h * (1 - r.bandHeight / 2))
                case 1:
                    // Dunes: two overlapping hills, a small moon.
                    Circle().fill(Color(r.shapeA))
                        .frame(width: m * 1.1, height: m * 1.1)
                        .position(x: w * r.x, y: h * 1.25)
                    Circle().fill(Color(r.band))
                        .frame(width: m * 0.95, height: m * 0.95)
                        .position(x: w * (0.7 + r.x * 0.5), y: h * 1.2)
                    Circle().fill(Color(r.shapeB))
                        .frame(width: m * 0.16, height: m * 0.16)
                        .position(x: w * (0.65 + r.y * 0.2), y: h * 0.24)
                case 2:
                    // Stripes with a disc.
                    Rectangle().fill(Color(r.shapeB))
                        .frame(width: w, height: h * 0.22)
                        .position(x: w / 2, y: h * (0.35 + r.y * 0.15))
                    Rectangle().fill(Color(r.band))
                        .frame(width: w, height: h * r.bandHeight)
                        .position(x: w / 2, y: h * (1 - r.bandHeight / 2))
                    Circle().fill(Color(r.shapeA))
                        .frame(width: m * r.size * 0.6, height: m * r.size * 0.6)
                        .position(x: w * (0.3 + r.x), y: h * 0.5)
                default:
                    // An arch with a sun inside it.
                    Capsule().fill(Color(r.band))
                        .frame(width: w * 0.5, height: h * 1.2)
                        .position(x: w * (0.3 + r.x * 0.8), y: h * 0.95)
                    Circle().fill(Color(r.shapeA))
                        .frame(width: w * 0.3, height: w * 0.3)
                        .position(x: w * (0.3 + r.x * 0.8), y: h * 0.5)
                    Capsule().fill(Color(r.shapeB)).opacity(0.8)
                        .frame(width: w * 0.45, height: h * 0.12)
                        .position(x: w * 0.05, y: h * (0.2 + r.y * 0.25))
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}
