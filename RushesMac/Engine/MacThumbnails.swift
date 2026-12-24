// RushesMac/Engine/MacThumbnails.swift
// Vignettes des clips (timeline, accueil, filtres), mises en cache mémoire.

import AppKit
import AVFoundation
import CoreImage

final class ThumbnailProvider: @unchecked Sendable {
    static let shared = ThumbnailProvider()

    private let cache = NSCache<NSString, NSImage>()
    private var generators: [String: AVAssetImageGenerator] = [:]
    private let lock = NSLock()
    let ciContext = CIContext(options: [.cacheIntermediates: false])

    private init() {
        cache.countLimit = 800
    }

    private func generator(for url: URL, maxSize: CGFloat) -> AVAssetImageGenerator {
        lock.lock()
        defer { lock.unlock() }
        let key = "\(url.path)#\(Int(maxSize))"
        if let g = generators[key] { return g }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: maxSize, height: maxSize)
        let tolerance = CMTime(seconds: 0.4, preferredTimescale: 600)
        g.requestedTimeToleranceBefore = tolerance
        g.requestedTimeToleranceAfter = tolerance
        generators[key] = g
        return g
    }

    func cgThumbnail(url: URL, time: Double, maxSize: CGFloat = 160) async -> CGImage? {
        let quantized = (max(0, time) * 2).rounded() / 2
        let gen = generator(for: url, maxSize: maxSize)
        return try? await gen.image(at: CMTime(seconds: quantized, preferredTimescale: 600)).image
    }

    func thumbnail(url: URL, time: Double, maxSize: CGFloat = 160) async -> NSImage? {
        let quantized = (max(0, time) * 2).rounded() / 2
        let key = "\(url.lastPathComponent)@\(quantized)@\(Int(maxSize))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let cg = await cgThumbnail(url: url, time: quantized, maxSize: maxSize) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(image, forKey: key)
        return image
    }

    /// Vignette avec un filtre appliqué (pour la grille des filtres).
    func filtered(_ cg: CGImage, preset: FilterPreset) -> NSImage? {
        let ci = CIImage(cgImage: cg)
        let out = FrameRenderer.applyLook(ci, filter: preset, adjust: Adjustments())
        guard let result = ciContext.createCGImage(out, from: out.extent) else { return nil }
        return NSImage(cgImage: result, size: NSSize(width: result.width, height: result.height))
    }
}
