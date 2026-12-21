// Rushes/Engine/ThumbnailProvider.swift
// Vignettes des clips (timeline, accueil, filtres), mises en cache mémoire.

import UIKit
import AVFoundation

final class ThumbnailProvider: @unchecked Sendable {
    static let shared = ThumbnailProvider()

    private let cache = NSCache<NSString, UIImage>()
    private var generators: [URL: AVAssetImageGenerator] = [:]
    private let lock = NSLock()

    private init() {
        cache.countLimit = 600
    }

    private func generator(for url: URL, maxSize: CGFloat) -> AVAssetImageGenerator {
        lock.lock()
        defer { lock.unlock() }
        if let g = generators[url] { return g }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: maxSize, height: maxSize)
        let tolerance = CMTime(seconds: 0.4, preferredTimescale: 600)
        g.requestedTimeToleranceBefore = tolerance
        g.requestedTimeToleranceAfter = tolerance
        generators[url] = g
        return g
    }

    func thumbnail(url: URL, time: Double, maxSize: CGFloat = 160) async -> UIImage? {
        let quantized = (max(0, time) * 2).rounded() / 2
        let key = "\(url.lastPathComponent)@\(quantized)@\(Int(maxSize))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let gen = generator(for: url, maxSize: maxSize)
        guard let result = try? await gen.image(at: CMTime(seconds: quantized, preferredTimescale: 600)) else {
            return nil
        }
        let image = UIImage(cgImage: result.image)
        cache.setObject(image, forKey: key)
        return image
    }
}
